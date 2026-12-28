// Client-triggered safety net for RC webhook drift.
//
// The RC webhook is the primary path that populates `subscriptions`. But
// real-world failure modes leave paying users with no row:
//   * webhook 5xx / network blip during delivery (RC retries, but a long
//     outage can exceed retry budget),
//   * RC fires INITIAL_PURCHASE with an anonymous app_user_id because the
//     user purchased before Purchases.logIn() completed (the SUBSCRIBER_ALIAS
//     event later links them, but we skip non-UUID app_user_ids in the
//     webhook),
//   * signature mismatch after a secret rotation,
//   * regional Supabase Edge outage.
//
// When any of these happen the RC SDK on-device still reports the user as
// Pro (it's pulled from RC's REST API), so the client's paywall shows
// "you're Pro" while every server AI call 403s — broken UX.
//
// The fix is to have the client call this function after sign-in. The server
// then independently queries RC's REST API (the authoritative source) and
// upserts the row. Idempotent: if the webhook already populated the row
// correctly we overwrite with the same data. Strictly additive: we never
// grant entitlement that RC says the user doesn't have.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  upsertSubscription,
  type SubscriptionStatus,
} from "../_shared/subscription-sync.ts";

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

interface RcEntitlement {
  expires_date: string | null;
  product_identifier?: string;
  purchase_date?: string;
}

interface RcSubscription {
  expires_date: string | null;
  period_type?: "trial" | "intro" | "normal";
  store?: string;
  is_sandbox?: boolean;
  purchase_date?: string;
}

interface RcSubscriber {
  entitlements?: Record<string, RcEntitlement | undefined>;
  subscriptions?: Record<string, RcSubscription | undefined>;
}

interface RcSubscriberResponse {
  subscriber?: RcSubscriber;
}

serve(async (req) => {
  const corsHeaders = buildCors(req);

  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return new Response(
      JSON.stringify({ error: "Method not allowed" }),
      {
        status: 405,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const rcSecretKey = Deno.env.get("REVENUECAT_SECRET_KEY");

    if (!rcSecretKey) {
      console.error("[reconcile] REVENUECAT_SECRET_KEY not configured");
      return new Response(
        JSON.stringify({ error: "server_misconfigured" }),
        {
          status: 500,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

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
    const entitlementId = "pro";

    // Query RC's REST API for the canonical state of this user. RC keys by
    // app_user_id; we set it to the Supabase user UUID via Purchases.logIn().
    const rcResponse = await fetch(
      `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(userId)}`,
      {
        method: "GET",
        headers: {
          Authorization: `Bearer ${rcSecretKey}`,
          Accept: "application/json",
        },
      },
    );

    if (rcResponse.status === 404) {
      // RC has no record of this user yet — they've never logged into RC on
      // any device, or RC's identity database is briefly inconsistent. Not
      // an error; just nothing to reconcile.
      return new Response(
        JSON.stringify({ isPro: false, status: null, source: "rc" }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    if (rcResponse.status >= 500) {
      const text = await rcResponse.text().catch(() => "");
      console.error("[reconcile] RC upstream error", rcResponse.status, text);
      return new Response(
        JSON.stringify({ error: "rc_upstream_error" }),
        {
          status: 502,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    if (!rcResponse.ok) {
      const text = await rcResponse.text().catch(() => "");
      console.error("[reconcile] RC error", rcResponse.status, text);
      return new Response(
        JSON.stringify({ error: "rc_error" }),
        {
          status: 502,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const rcBody = (await rcResponse.json()) as RcSubscriberResponse;
    const subscriber = rcBody?.subscriber;
    const entitlement = subscriber?.entitlements?.[entitlementId];

    const now = Date.now();
    const expiresMs = entitlement?.expires_date
      ? Date.parse(entitlement.expires_date)
      : NaN;
    const isActive = Number.isFinite(expiresMs) && expiresMs > now;

    // RC stores per-product detail on subscriptions[product_id]. Match by the
    // entitlement's product_identifier (the product that grants `pro`).
    const productId = entitlement?.product_identifier ?? null;
    const productDetail = productId
      ? subscriber?.subscriptions?.[productId]
      : undefined;

    let status: SubscriptionStatus;
    if (isActive && productDetail?.period_type === "trial") {
      status = "in_trial";
    } else if (isActive) {
      status = "active";
    } else {
      status = "expired";
    }

    // If RC says the entitlement is expired and we have no existing row,
    // don't bother writing one — the webhook will handle the lifecycle. The
    // safety net only needs to backfill rows that grant access; it doesn't
    // need to invent expired tombstones from scratch.
    if (status === "expired") {
      const adminCheck = createClient(supabaseUrl, supabaseServiceKey);
      const { data: existing } = await adminCheck
        .from("subscriptions")
        .select("id")
        .eq("user_id", userId)
        .eq("entitlement_id", entitlementId)
        .maybeSingle();
      if (!existing) {
        return new Response(
          JSON.stringify({ isPro: false, status: null, source: "rc" }),
          {
            status: 200,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          },
        );
      }
    }

    const adminClient = createClient(supabaseUrl, supabaseServiceKey);
    const { error: upsertError } = await upsertSubscription(adminClient, {
      user_id: userId,
      rc_app_user_id: userId,
      entitlement_id: entitlementId,
      product_id: productId,
      status,
      expires_at: Number.isFinite(expiresMs)
        ? new Date(expiresMs).toISOString()
        : null,
      original_purchase_at: productDetail?.purchase_date
        ? new Date(productDetail.purchase_date).toISOString()
        : entitlement?.purchase_date
          ? new Date(entitlement.purchase_date).toISOString()
          : null,
      environment: productDetail?.is_sandbox ? "sandbox" : "production",
      raw_event: { source: "reconcile", subscriber },
    });

    if (upsertError) {
      console.error("[reconcile] upsert failed", upsertError);
      return new Response(
        JSON.stringify({ error: "upsert_failed" }),
        {
          status: 500,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const isPro = status === "active" || status === "in_trial";
    return new Response(
      JSON.stringify({ isPro, status, source: "rc" }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    console.error("[reconcile] unexpected error:", err);
    const message = err instanceof Error ? err.message : "Internal server error";
    return new Response(
      JSON.stringify({ error: message }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
