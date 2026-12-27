// supabase/functions/_shared/fatsecret.ts

// --- OAuth Token Cache ---

interface TokenCache {
  token: string;
  expiresAt: number;
}

let cachedToken: TokenCache | null = null;

export async function getAccessToken(): Promise<string> {
  const now = Date.now();
  if (cachedToken && now < cachedToken.expiresAt - 5 * 60 * 1000) {
    return cachedToken.token;
  }

  const clientId = Deno.env.get("FATSECRET_CLIENT_ID");
  const clientSecret = Deno.env.get("FATSECRET_CLIENT_SECRET");
  if (!clientId || !clientSecret) {
    throw new Error("FatSecret credentials not configured");
  }

  const response = await fetch("https://oauth.fatsecret.com/connect/token", {
    method: "POST",
    headers: {
      Authorization: `Basic ${btoa(`${clientId}:${clientSecret}`)}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: "grant_type=client_credentials&scope=basic barcode premier",
  });

  if (!response.ok) {
    const text = await response.text();
    throw new Error(`FatSecret token error: ${response.status} ${text}`);
  }

  const data = await response.json();
  cachedToken = {
    token: data.access_token,
    expiresAt: now + data.expires_in * 1000,
  };

  return cachedToken.token;
}

// --- API Caller ---

export interface FatSecretError {
  code: number;
  message: string;
}

export class FatSecretApiError extends Error {
  code: number;
  constructor(code: number, message: string) {
    super(message);
    this.name = "FatSecretApiError";
    this.code = code;
  }
}

export async function callFatSecret(
  method: string,
  params: Record<string, string | number> = {},
  retried = false,
): Promise<any> {
  const token = await getAccessToken();

  const searchParams = new URLSearchParams({
    method,
    format: "json",
  });
  for (const [key, val] of Object.entries(params)) {
    searchParams.set(key, String(val));
  }

  const url = `https://platform.fatsecret.com/rest/server.api?${searchParams.toString()}`;
  const response = await fetch(url, {
    headers: { Authorization: `Bearer ${token}` },
  });

  if (response.status === 429) {
    throw new FatSecretApiError(429, "Rate limit exceeded");
  }

  if (!response.ok) {
    throw new FatSecretApiError(
      response.status,
      `HTTP ${response.status}: ${await response.text()}`,
    );
  }

  const data = await response.json();

  // FatSecret returns 200 with error object on API errors
  if (data.error) {
    const err = data.error;
    // Code 13 = invalid token — refresh once and retry
    if (err.code === 13 && !retried) {
      cachedToken = null;
      return callFatSecret(method, params, true);
    }
    throw new FatSecretApiError(err.code, err.message);
  }

  return data;
}

// --- Serving Normalization ---

const OZ_TO_GRAMS = 28.3495;

export interface NormalizedServing {
  servingId: string;
  description: string;
  // Always grams when present. FatSecret's oz servings are converted (×28.3495);
  // ml servings are passed through 1:1 (standard calorie-tracker approximation).
  metricAmount?: number;
  metricUnit?: "g";
  macros: {
    kcal: number;
    protein: number;
    fat: number;
    carbs: number;
    fiber?: number;
    sugar?: number;
    sodium?: number;
    potassium?: number;
  };
  extendedNutrients?: Record<string, number>;
}

export function normalizeServing(fsServing: any): NormalizedServing {
  const rawUnit = fsServing.metric_serving_unit
    ? fsServing.metric_serving_unit.toLowerCase()
    : undefined;
  const rawAmount = fsServing.metric_serving_amount
    ? parseFloat(fsServing.metric_serving_amount)
    : undefined;

  let metricAmount: number | undefined;
  if (rawAmount != null && !isNaN(rawAmount) && rawAmount > 0) {
    if (rawUnit === "g" || rawUnit === "ml") {
      metricAmount = rawAmount;
    } else if (rawUnit === "oz") {
      metricAmount = rawAmount * OZ_TO_GRAMS;
    }
  }

  return {
    servingId: String(fsServing.serving_id),
    description: fsServing.serving_description || "1 serving",
    metricAmount,
    metricUnit: metricAmount != null ? "g" : undefined,
    macros: {
      kcal: Math.round(parseFloat(fsServing.calories || "0")),
      protein:
        Math.round(parseFloat(fsServing.protein || "0") * 10) / 10,
      fat: Math.round(parseFloat(fsServing.fat || "0") * 10) / 10,
      carbs:
        Math.round(parseFloat(fsServing.carbohydrate || "0") * 10) / 10,
      ...(fsServing.fiber != null && {
        fiber: Math.round(parseFloat(fsServing.fiber) * 10) / 10,
      }),
      ...(fsServing.sugar != null && {
        sugar: Math.round(parseFloat(fsServing.sugar) * 10) / 10,
      }),
      ...(fsServing.sodium != null && {
        sodium: Math.round(parseFloat(fsServing.sodium)),
      }),
      ...(fsServing.potassium != null && {
        potassium: Math.round(parseFloat(fsServing.potassium)),
      }),
    },
    extendedNutrients: extractExtendedNutrients(fsServing),
  };
}

const FS_EXTENDED_FIELDS: Record<string, string> = {
  saturated_fat: "saturatedFat",
  polyunsaturated_fat: "polyunsaturatedFat",
  monounsaturated_fat: "monounsaturatedFat",
  trans_fat: "transFat",
  cholesterol: "cholesterol",
  vitamin_a: "vitaminA",
  vitamin_c: "vitaminC",
  vitamin_d: "vitaminD",
  vitamin_e: "vitaminE",
  vitamin_k: "vitaminK",
  vitamin_b6: "vitaminB6",
  vitamin_b12: "vitaminB12",
  folate: "folate",
  niacin: "niacin",
  calcium: "calcium",
  iron: "iron",
  magnesium: "magnesium",
  phosphorus: "phosphorus",
  zinc: "zinc",
  caffeine: "caffeine",
};

function extractExtendedNutrients(fsServing: any): Record<string, number> | undefined {
  const ext: Record<string, number> = {};
  for (const [fsKey, ourKey] of Object.entries(FS_EXTENDED_FIELDS)) {
    if (fsServing[fsKey] != null) {
      const val = parseFloat(fsServing[fsKey]);
      if (!isNaN(val)) {
        ext[ourKey] = Math.round(val * 100) / 100;
      }
    }
  }
  return Object.keys(ext).length > 0 ? ext : undefined;
}

/**
 * Normalizes a FatSecret food's servings array.
 * FatSecret quirk: if there's exactly 1 serving, it's an object not an array.
 */
export function normalizeServings(food: any): NormalizedServing[] {
  const servingsObj = food.servings?.serving;
  if (!servingsObj) return [];

  const servingsArray = Array.isArray(servingsObj)
    ? servingsObj
    : [servingsObj];

  return servingsArray.map(normalizeServing);
}

/**
 * Pick the best default serving:
 * 1. First serving with metric_serving_unit === 'g'
 * 2. Fall back to first serving
 */
export function pickDefaultServingId(
  servings: NormalizedServing[],
): string | undefined {
  if (servings.length === 0) return undefined;
  const gramServing = servings.find((s) => s.metricUnit === "g");
  return gramServing?.servingId ?? servings[0].servingId;
}

/**
 * Normalize a barcode to 13-digit GTIN (zero-pad UPC-A/EAN-8).
 */
export function normalizeBarcode(barcode: string): string {
  const digits = barcode.replace(/\D/g, "");
  if (digits.length < 13) {
    return digits.padStart(13, "0");
  }
  return digits;
}
