// Account deletion — permanently removes the user's account and all associated data.
//
// Apple App Store Review Guideline 5.1.1(v) requires deletion, not deactivation:
//   "Only offering to temporarily deactivate or disable an account is
//    insufficient."
// So we hard-delete auth.users, and Postgres CASCADE handles every FK'd table:
// profiles, subscriptions, food_entries, documents, saved_entries,
// weight_entries, custom_meals, user_goals, api_usage, favorite_foods,
// nutrition_feedback. Storage objects live outside Postgres CASCADE and are
// cleaned up explicitly below.
//
// Subscription continuity after delete:
//   * Apple keeps billing the user's Apple ID — iOS subscriptions cannot be
//     cancelled server-side. The client surfaces a pre-delete warning + a
//     deep link to App Store Subscriptions (see components/SettingsModal.tsx
//     `handleDeleteAccount`) and asks the user to cancel before deleting.
//   * If the user re-signs-up (any email, any provider) on the same Apple ID
//     while their subscription is still active, `subscription-reconcile`
//     recreates their subscriptions row from RC's REST API on the next
//     sign-in. They get Pro back automatically — no manual recovery needed.
//
// Client-side responsibilities (see components/SettingsModal.tsx):
//   * Show pre-delete warning UI with Apple subscription-management link.
//   * Call `Purchases.logOut()` after this function returns — otherwise RC
//     recreates the customer on next launch (per RevenueCat's docs).
//   * Sign out and purge MMKV.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import {
  createClient,
  type SupabaseClient,
} from "https://esm.sh/@supabase/supabase-js@2";
import { revokeAppleAccess } from "./apple.ts";

const ALLOWED_ORIGINS = new Set([
  "https://notecal.app",
  "http://localhost:8081",
]);

function buildCors(req: Request) {
  const origin = req.headers.get("origin") ?? "";
  const allowed = ALLOWED_ORIGINS.has(origin) ? origin : "";
  return {
    "Access-Control-Allow-Origin": allowed,
    "Access-Control-Allow-Headers":
      "authorization, x-client-info, apikey, content-type",
    "Vary": "Origin",
  };
}

const STORAGE_PAGE_SIZE = 1000;

type Bucket = ReturnType<SupabaseClient["storage"]["from"]>;

async function listFiles(bucket: Bucket, folder: string): Promise<string[]> {
  const paths: string[] = [];
  for (let offset = 0; ; offset += STORAGE_PAGE_SIZE) {
    const { data, error } = await bucket.list(folder, {
      limit: STORAGE_PAGE_SIZE,
      offset,
    });
    if (error) {
      console.error(`[account-delete] list ${folder} failed:`, error);
      return paths;
    }
    for (const item of data) {
      const path = `${folder}/${item.name}`;
      // Storage returns subfolders as entries with a null id.
      if (item.id === null) paths.push(...await listFiles(bucket, path));
      else paths.push(path);
    }
    if (data.length < STORAGE_PAGE_SIZE) return paths;
  }
}

serve(async (req) => {
  const corsHeaders = buildCors(req);

  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

    const authHeader = req.headers.get("authorization");
    if (!authHeader) {
      return new Response(
        JSON.stringify({ error: "Missing authorization header" }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const token = authHeader.replace("Bearer ", "");
    const anonClient = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
    });

    const {
      data: { user },
      error: userError,
    } = await anonClient.auth.getUser(token);

    if (userError || !user) {
      return new Response(
        JSON.stringify({ error: "Invalid or expired token" }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const userId = user.id;
    const adminClient = createClient(supabaseUrl, supabaseServiceKey);

    // ---- Sign in with Apple -------------------------------------------------
    // Best-effort: Apple requires the deletion to go ahead even if this fails.
    // Older app versions send no body.
    const { appleCode } = await req.json().catch(() => ({}));
    if (appleCode) {
      const id = Deno.env.get("APPLE_KEY_ID");
      const pem = Deno.env.get("APPLE_PRIVATE_KEY");
      try {
        if (!id || !pem) throw new Error("APPLE_KEY_ID or APPLE_PRIVATE_KEY is not set");
        await revokeAppleAccess(appleCode, { id, pem });
      } catch (error) {
        console.error("[account-delete] Apple revoke failed:", error);
      }
    }

    // ---- Storage cleanup ---------------------------------------------------
    // Storage objects live outside Postgres so CASCADE doesn't reach them.
    // Best-effort: log errors but don't abort — leaving a few orphan blobs is
    // better than failing the delete and leaving the user half-stuck.
    const photos = adminClient.storage.from("weight-photos");
    const paths = await listFiles(photos, userId);
    for (let i = 0; i < paths.length; i += STORAGE_PAGE_SIZE) {
      const { error: removeError } = await photos.remove(
        paths.slice(i, i + STORAGE_PAGE_SIZE),
      );
      if (removeError) {
        console.error(
          "[account-delete] remove weight-photos failed:",
          removeError,
        );
      }
    }

    // ---- Revoke sessions ---------------------------------------------------
    // deleteUser invalidates sessions implicitly, but doing this first means a
    // half-deleted state (deleteUser fails) still can't be reached via a
    // cached JWT on another device.
    const { error: signOutError } =
      await adminClient.auth.admin.signOut(userId, "global");
    if (signOutError) {
      console.error("[account-delete] global sign-out failed:", signOutError);
    }

    // ---- Hard-delete auth.users (CASCADE handles everything else) ----------
    // Confirmed via pg_constraint audit — every user-owned FK is ON DELETE
    // CASCADE: profiles, subscriptions, food_entries, documents,
    // saved_entries, weight_entries, custom_meals, user_goals, api_usage,
    // favorite_foods, nutrition_feedback. If this fails, return an error so
    // the client can retry — the user is NOT considered deleted until this
    // succeeds.
    const { error: deleteError } =
      await adminClient.auth.admin.deleteUser(userId);
    if (deleteError) {
      console.error(
        "[account-delete] auth.admin.deleteUser failed:",
        deleteError,
      );
      return new Response(
        JSON.stringify({ error: deleteError.message }),
        {
          status: 500,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    return new Response(
      JSON.stringify({ success: true, mode: "hard-delete" }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    console.error("[account-delete] unexpected error:", err);
    const message =
      err instanceof Error ? err.message : "Internal server error";
    return new Response(
      JSON.stringify({ error: message }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
