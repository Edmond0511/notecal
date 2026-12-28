// auth-precheck: detects whether an email is registered with NoteCal and which
// auth providers are linked to it. Used by the sign-up form (and the sign-in
// form on credential failure) to render a friendly "Continue with Google"
// redirect instead of the bare Supabase "user already exists" / "invalid
// credentials" errors.
//
// This endpoint is unauthenticated by design: sign-up flows can't carry a
// user JWT. Requests are limited per IP in the database (check_and_record_usage)
// and successful lookups are cached for 5 minutes. See spec §7.
//
// Failure mode is deliberately fail-open: if the limit is reached or an
// RPC errors, we return `{ exists: false, providers: [] }` so the client
// proceeds with the actual signUp/signInWithPassword call. The real Supabase
// response will catch the genuine collision; precheck is a UX nicety, not
// the correctness boundary.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import { clientIp, isWithinLimit } from "./usage-limit.ts";

// ── CORS ──────────────────────────────────────────────────────────────────
// Native React Native calls send no Origin header; the Vercel page may call
// this from notecal.app; localhost is for dev. Any other origin is rejected.
const ALLOWED_ORIGINS = new Set<string>([
  "https://notecal.app",
  "http://localhost:3000",
  "http://localhost:8081",
  "http://localhost:19006",
]);

function corsHeaders(origin: string | null): Record<string, string> {
  const allowOrigin =
    origin && ALLOWED_ORIGINS.has(origin) ? origin : "";
  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers":
      "authorization, x-client-info, apikey, content-type",
    "Vary": "Origin",
  };
}

// ── Response cache ────────────────────────────────────────────────────────
const CACHE_TTL_MS = 5 * 60_000;
type CacheEntry = { result: PrecheckResult; expiresAt: number };
const responseCache = new Map<string, CacheEntry>();

function getCached(email: string): PrecheckResult | null {
  const entry = responseCache.get(email);
  if (!entry) return null;
  if (entry.expiresAt < Date.now()) {
    responseCache.delete(email);
    return null;
  }
  return entry.result;
}

function setCached(email: string, result: PrecheckResult): void {
  responseCache.set(email, { result, expiresAt: Date.now() + CACHE_TTL_MS });
}

// ── Types ─────────────────────────────────────────────────────────────────
type Provider = "email" | "google" | "apple";
interface PrecheckResult {
  exists: boolean;
  providers: Provider[];
}

const FAIL_OPEN: PrecheckResult = { exists: false, providers: [] };

// ── Handler ───────────────────────────────────────────────────────────────
const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const adminClient = createClient(supabaseUrl, supabaseServiceKey, {
  auth: { persistSession: false, autoRefreshToken: false },
});

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("origin");
  const headers = { ...corsHeaders(origin), "Content-Type": "application/json" };

  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers });
  }

  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers,
    });
  }

  let body: { email?: unknown };
  try {
    body = await req.json();
  } catch {
    return new Response(JSON.stringify({ error: "Invalid JSON body" }), {
      status: 400,
      headers,
    });
  }

  const rawEmail = typeof body.email === "string" ? body.email : "";
  const email = rawEmail.trim().toLowerCase();
  if (!email || !email.includes("@") || email.length > 254) {
    return new Response(JSON.stringify({ error: "Invalid email" }), {
      status: 400,
      headers,
    });
  }

  // Checked before the cache so cached replies count too. A 200 rather than a
  // 429 because shipped clients proceed with the real auth call on this reply.
  if (!(await isWithinLimit(adminClient, clientIp(req.headers)))) {
    return new Response(JSON.stringify(FAIL_OPEN), { status: 200, headers });
  }

  // Cache hit skips the lookup.
  const cached = getCached(email);
  if (cached) {
    return new Response(JSON.stringify(cached), { status: 200, headers });
  }

  try {
    const { data, error } = await adminClient.rpc("lookup_email_providers", {
      email_in: email,
    });

    if (error || !data) {
      console.warn("[auth-precheck] rpc error:", error?.message);
      return new Response(JSON.stringify(FAIL_OPEN), { status: 200, headers });
    }

    // Normalise unknown providers out so the client only sees the union we
    // actually support. Defensive — Supabase could add new providers in the
    // future and we'd rather return [] than a value the client can't handle.
    const rawProviders: unknown = (data as { providers?: unknown }).providers;
    const providers: Provider[] = Array.isArray(rawProviders)
      ? rawProviders.filter(
          (p): p is Provider =>
            p === "email" || p === "google" || p === "apple",
        )
      : [];
    const result: PrecheckResult = {
      exists: Boolean((data as { exists?: unknown }).exists),
      providers,
    };

    setCached(email, result);
    return new Response(JSON.stringify(result), { status: 200, headers });
  } catch (err) {
    console.warn("[auth-precheck] unexpected error:", (err as Error)?.message);
    return new Response(JSON.stringify(FAIL_OPEN), { status: 200, headers });
  }
});
