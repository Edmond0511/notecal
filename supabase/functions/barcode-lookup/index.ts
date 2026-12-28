import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  callFatSecret,
  FatSecretApiError,
  normalizeBarcode,
  normalizeServings,
  pickDefaultServingId,
  type NormalizedServing,
} from "../_shared/fatsecret.ts";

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

interface BarcodeRequest {
  barcode: string;
}

interface BarcodeResponse {
  barcode: string;
  foodId: string;
  name: string;
  brand?: string;
  imageUrl?: string;
  servings: NormalizedServing[];
  defaultServingId?: string;
}

async function sha256Hex(input: string): Promise<string> {
  const buf = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(input),
  );
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

interface RateLimitDecision {
  response?: Response;
  pendingRowId: number | null;
}

async function checkRateLimit(
  supabase: any,
  userId: string,
  ipHash: string,
  requestType: string,
  cost: number,
  corsHeaders: Record<string, string>,
): Promise<RateLimitDecision> {
  try {
    const { data, error } = await supabase.rpc("check_and_record_usage", {
      p_user_id: userId,
      p_ip_hash: ipHash,
      p_request_type: requestType,
      p_cost_credits: cost,
    });

    if (error) {
      console.error("[RateLimit] RPC error, failing closed:", error);
      return {
        pendingRowId: null,
        response: new Response(
          JSON.stringify({ error: "rate_limit_unavailable" }),
          {
            status: 503,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          },
        ),
      };
    }

    const row = Array.isArray(data) ? data[0] : data;
    if (!row) {
      console.error("[RateLimit] RPC returned no row, failing closed");
      return {
        pendingRowId: null,
        response: new Response(
          JSON.stringify({ error: "rate_limit_unavailable" }),
          {
            status: 503,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          },
        ),
      };
    }

    if (!row.allowed) {
      const retryAfter = row.retry_after_seconds ?? 60;
      const remaining = Math.max(0, (row.limit_day ?? 0) - (row.used_day ?? 0));
      return {
        pendingRowId: null,
        response: new Response(
          JSON.stringify({
            error: "rate_limit_exceeded",
            reason: row.reason,
            usedDay: row.used_day,
            limitDay: row.limit_day,
            usedMinute: row.used_minute,
            limitMinute: row.limit_minute,
            retryAfterSeconds: retryAfter,
          }),
          {
            status: 429,
            headers: {
              ...corsHeaders,
              "Content-Type": "application/json",
              "Retry-After": String(retryAfter),
              "X-RateLimit-Limit": String(row.limit_day ?? 0),
              "X-RateLimit-Remaining": String(remaining),
            },
          },
        ),
      };
    }

    return { pendingRowId: row.pending_row_id ?? null };
  } catch (e) {
    console.error("[RateLimit] Unexpected error, failing closed:", e);
    return {
      pendingRowId: null,
      response: new Response(
        JSON.stringify({ error: "rate_limit_unavailable" }),
        {
          status: 503,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      ),
    };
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
    const supabase = createClient(supabaseUrl, supabaseServiceKey);

    // --- Auth gate: require valid Bearer JWT ---
    const authHeader = req.headers.get("authorization");
    if (!authHeader) {
      return new Response(
        JSON.stringify({ error: "unauthenticated" }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const token = authHeader.replace("Bearer ", "");
    let userId: string;
    try {
      const anonClient = createClient(supabaseUrl, supabaseAnonKey, {
        global: { headers: { Authorization: `Bearer ${token}` } },
      });
      const { data: { user }, error: authErr } = await anonClient.auth.getUser(
        token,
      );
      if (authErr || !user) {
        return new Response(
          JSON.stringify({ error: "unauthenticated" }),
          {
            status: 401,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          },
        );
      }
      userId = user.id;
    } catch (_e) {
      return new Response(
        JSON.stringify({ error: "unauthenticated" }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    // IP hash for rate-limit logging.
    const xff = req.headers.get("x-forwarded-for") ?? "";
    const clientIp = xff.split(",")[0].trim() || "unknown";
    const ipHash = await sha256Hex(clientIp);

    const { barcode }: BarcodeRequest = await req.json();

    if (!barcode || typeof barcode !== "string" || barcode.trim().length === 0) {
      return new Response(
        JSON.stringify({ error: "Barcode is required" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // Validate barcode shape: numeric, 8-14 digits (covers EAN-8, UPC-A,
    // EAN-13, ITF-14, GTIN variants).
    const trimmed = barcode.trim();
    if (!/^\d{8,14}$/.test(trimmed)) {
      return new Response(
        JSON.stringify({ error: "Invalid barcode format (expected 8-14 digits)" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // Rate limit before any FatSecret call.
    const rl = await checkRateLimit(supabase, userId, ipHash, "barcode", 1, corsHeaders);
    if (rl.response) return rl.response;

    const normalizedBarcode = normalizeBarcode(trimmed);

    // Resolve barcode → full food in a single call (v2 returns the food object directly).
    // Not-found is signaled with FatSecret error code 211.
    let food: any;
    try {
      const barcodeData = await callFatSecret("food.find_id_for_barcode.v2", {
        barcode: normalizedBarcode,
      });
      console.log("[barcode-lookup] find_id_for_barcode.v2", {
        rawScanInput: trimmed,
        normalizedSent: normalizedBarcode,
      });
      food = barcodeData.food;
    } catch (err) {
      if (err instanceof FatSecretApiError && (err.code === 8 || err.code === 211)) {
        return new Response(
          JSON.stringify({ error: "not_found" }),
          { status: 404, headers: { ...corsHeaders, "Content-Type": "application/json" } },
        );
      }
      throw err;
    }

    if (!food) {
      return new Response(
        JSON.stringify({ error: "not_found" }),
        { status: 404, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const foodId = String(food.food_id);
    const servings = normalizeServings(food);
    const defaultServingId = pickDefaultServingId(servings);

    const result: BarcodeResponse = {
      barcode: normalizedBarcode,
      foodId,
      name: food.food_name || "Unknown Product",
      brand: food.brand_name || undefined,
      imageUrl: food.food_images?.food_image?.[0]?.image_url || undefined,
      servings,
      defaultServingId,
    };

    return new Response(
      JSON.stringify({ ...result, cached: false }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    if (err instanceof FatSecretApiError && err.code === 429) {
      return new Response(
        JSON.stringify({ error: "Rate limit exceeded" }),
        { status: 429, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }
    const detail =
      err instanceof FatSecretApiError
        ? { error: "fatsecret_api_error", code: err.code, message: err.message }
        : err instanceof Error
        ? { error: "internal", name: err.name, message: err.message }
        : { error: "internal", message: String(err) };
    console.error("[barcode-lookup] Error:", detail);
    return new Response(
      JSON.stringify(detail),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});
