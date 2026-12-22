import type { Candidate } from "./types.ts";

const SEARCH_URL = "https://search.openfoodfacts.org/search";
const FIELDS = [
  "code",
  "product_name",
  "brands",
  "nutriments",
  "product_quantity_unit",
  "serving_quantity",
  "nutrition_data_per",
];

export async function searchOpenFoodFacts(
  query: string,
  fetchFn: typeof fetch = fetch,
): Promise<Candidate[]> {
  const q = plainWords(query);
  if (!q) return [];
  try {
    const response = await fetchFn(SEARCH_URL, {
      method: "POST",
      headers: { "Content-Type": "application/json", "User-Agent": "NoteCal/1.0" },
      body: JSON.stringify({ q, page_size: 10, fields: FIELDS }),
      signal: AbortSignal.timeout(4000),
    });
    if (!response.ok) {
      console.warn(`Open Food Facts search failed: ${response.status}`);
      return [];
    }
    const { hits } = await response.json();
    return hits.flatMap((hit: Record<string, unknown>) => toCandidate(hit) ?? []);
  } catch (error) {
    console.warn(`Open Food Facts search failed: ${error instanceof Error ? error.name : "unknown"}`);
    return [];
  }
}

// The search reads Lucene syntax, so punctuation and AND/OR/NOT would act as operators.
function plainWords(query: string): string {
  return query.toLowerCase().replace(/[^\p{L}\p{M}\p{N}']+/gu, " ").trim();
}

function toCandidate(hit: Record<string, unknown>): Candidate | null {
  const code = String(hit.code ?? "");
  const name = typeof hit.product_name === "string" ? hit.product_name.trim() : "";
  const nutriments = (hit.nutriments ?? {}) as Record<string, unknown>;
  const per100 = (key: string) => amount(nutriments[`${key}_100g`]);
  const milligrams = (key: string) => {
    const grams = per100(key);
    return grams === undefined || grams > 100 ? undefined : Math.round(grams * 1000);
  };

  const kcal = per100("energy-kcal");
  const protein = per100("proteins");
  const fat = per100("fat");
  const carbs = per100("carbohydrates");
  if (!/^\d+$/.test(code) || !name || kcal === undefined || kcal > 900) return null;
  if ((protein ?? 0) + (fat ?? 0) + (carbs ?? 0) > 105) return null;

  const isLiquid = hit.product_quantity_unit === "ml" || hit.nutrition_data_per === "100ml";
  return {
    id: `off:${code}`,
    tier: "community",
    name,
    brand: brandNames(hit.brands),
    url: `https://world.openfoodfacts.org/product/${code}`,
    basis: isLiquid ? "100ml" : "100g",
    macros: {
      kcal,
      protein,
      fat,
      carbs,
      fiber: per100("fiber"),
      sugar: per100("sugars"),
      sodium: milligrams("sodium"),
      potassium: milligrams("potassium"),
    },
    servingGrams: amount(hit.serving_quantity) || null,
    portions: [],
  };
}

function amount(value: unknown): number | undefined {
  return typeof value === "number" && Number.isFinite(value) && value >= 0 ? value : undefined;
}

// Brands arrive as ["xx:Barr", "xx:Irn-Bru"].
function brandNames(brands: unknown): string | null {
  if (!Array.isArray(brands)) return null;
  return brands.map((brand) => String(brand).replace(/^[a-z]{2}:/, "").trim()).filter(Boolean).join(", ") || null;
}
