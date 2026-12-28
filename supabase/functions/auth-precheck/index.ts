// auth-precheck: detects whether an email is registered with NoteCal and which
// auth providers are linked to it. Used by the sign-up form (and the sign-in
// form on credential failure) to render a friendly "Continue with Google"
// redirect instead of the bare Supabase "user already exists" / "invalid
// credentials" errors.
//
// This endpoint is unauthenticated by design — sign-up flows can't carry a
// user JWT. To mitigate the email-enumeration oracle inherent in Pattern A
// collision detection, requests are rate-limited per IP (10 req/min) and
// successful lookups are cached for 5 minutes. Major consumer apps (ChatGPT,
// Claude, Notion) accept this same tradeoff. See spec §7.
//
// Failure mode is deliberately fail-open: if rate-limiting kicks in or the
// RPC errors, we return `{ exists: false, providers: [] }` so the client
// proceeds with the actual signUp/signInWithPassword call. The real Supabase
// response will catch the genuine collision; precheck is a UX nicety, not
// the correctness boundary.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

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

// ── Rate limiting (per-instance, in-memory) ───────────────────────────────
// In-memory means an attacker on a botnet hitting different edge instances
// can bypass this; that's why we accept the leakage and rely on the 5-min
// cache to make repeat queries cheap. Fail-open under load: never block a
// legitimate user, just empty-result the precheck and let the real auth
// call enforce.
const RATE_LIMIT_MAX = 10;
const RATE_LIMIT_WINDOW_MS = 60_000;
const rateLimitBucket = new Map<string, { count: number; resetAt: number }>();

function isRateLimited(ip: string): boolean {
  const now = Date.now();
  const entry = rateLimitBucket.get(ip);
  if (!entry || entry.resetAt < now) {
    rateLimitBucket.set(ip, { count: 1, resetAt: now + RATE_LIMIT_WINDOW_MS });
    return false;
  }
  entry.count += 1;
  return entry.count > RATE_LIMIT_MAX;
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

  // Best-effort IP extraction. Supabase Edge Runtime forwards client IP via
  // x-forwarded-for; fall back to a sentinel so the bucket still functions
  // even when the header is missing (treats all unknown-IP traffic as one).
  const ip =
    req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ||
    req.headers.get("cf-connecting-ip") ||
    "unknown";

  if (isRateLimited(ip)) {
    // Fail-open: return empty result so client proceeds with real auth call.
    // We deliberately do NOT 429 here to avoid leaking rate-limit state to
    // attackers timing the response.
    return new Response(JSON.stringify(FAIL_OPEN), { status: 200, headers });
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

  // Cache hit short-circuits the DB roundtrip.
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
