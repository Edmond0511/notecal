import type { Candidate, FoodKind, Macros } from "./types.ts";

const SEARCH_URL = "https://api.nal.usda.gov/fdc/v1/foods/search";
const GENERIC_TYPES = ["Foundation", "SR Legacy", "Survey (FNDDS)"];
const MAX_ROWS = 12;
const CALORIE_IDS = [1008, 2047, 2048];
const NUTRIENT_IDS: Record<Exclude<keyof Macros, "kcal">, number> = {
  protein: 1003,
  fat: 1004,
  carbs: 1005,
  fiber: 1079,
  sugar: 2000,
  sodium: 1093,
  potassium: 1092,
};

interface UsdaFood {
  fdcId: number;
  description: string;
  dataType: string;
  brandName?: string;
  brandOwner?: string;
  servingSize?: number;
  servingSizeUnit?: string;
  householdServingFullText?: string;
  foodNutrients?: { nutrientId: number; value?: number }[];
  foodMeasures?: { disseminationText?: string; gramWeight?: number }[];
}

function toCandidate(food: UsdaFood): Candidate | null {
  const values = new Map(food.foodNutrients?.map((n) => [n.nutrientId, n.value]));
  const kcal = CALORIE_IDS.map((id) => values.get(id)).find((v) => v != null);
  if (kcal == null) return null;

  const macros: Candidate["macros"] = { kcal };
  for (const [name, id] of Object.entries(NUTRIENT_IDS)) {
    const value = values.get(id);
    if (value != null) macros[name as keyof Macros] = value;
  }

  const unit = food.servingSizeUnit?.toLowerCase() ?? "";
  const isVolume = unit === "ml" || unit === "mlt";
  const isWeight = unit === "g" || unit === "grm";
  // For a 100ml basis this holds millilitres, so it scales the same way.
  const servingGrams = isVolume || isWeight ? food.servingSize || null : null;

  const portions: Candidate["portions"] = [];
  if (food.householdServingFullText && servingGrams) {
    portions.push({ label: food.householdServingFullText, grams: servingGrams });
  }
  for (const { disseminationText, gramWeight } of food.foodMeasures ?? []) {
    if (disseminationText && gramWeight) {
      portions.push({ label: disseminationText, grams: gramWeight });
    }
  }

  return {
    id: `usda:${food.fdcId}`,
    tier: "government",
    name: food.description,
    brand: food.dataType === "Branded" ? food.brandName || food.brandOwner || null : null,
    url: `https://fdc.nal.usda.gov/food-details/${food.fdcId}/nutrients`,
    basis: isVolume ? "100ml" : "100g",
    macros,
    servingGrams,
    portions,
  };
}

// USDA answers HTTP 400 to symbols such as "/" and reads others, like a leading "-", as operators.
// It also finds nothing for accented Latin words: "jalapeño" gives no rows.
function cleanQuery(query: string): string {
  return query
    .toLowerCase()
    .normalize("NFD")
    .replace(/(\p{Script=Latin})\p{M}+/gu, "$1")
    .normalize("NFC")
    .replace(/’/g, "'")
    .replace(/(?<![\p{L}\p{M}\p{N}])['&-]|['&-](?![\p{L}\p{N}])/gu, " ")
    .replace(/(?<!\p{N})\.|\.(?!\p{N})|(?<!\p{N} ?)%/gu, " ")
    .replace(/[^\p{L}\p{M}\p{N}%'&.-]+/gu, " ")
    .trim();
}

export async function searchUsda(
  query: string,
  kind: FoodKind,
  apiKey: string,
  fetchFn: typeof fetch = fetch,
  brand: string | null = null,
): Promise<Candidate[]> {
  const cleaned = cleanQuery(query);
  if (!cleaned) return [];
  try {
    const response = await fetchFn(SEARCH_URL, {
      method: "POST",
      signal: AbortSignal.timeout(4000),
      headers: { "Content-Type": "application/json", "X-Api-Key": apiKey },
      body: JSON.stringify({
        query: cleaned,
        dataType: kind === "packaged" ? ["Branded"] : GENERIC_TYPES,
        // USDA ranks by the food's words, so the named brand can come after dozens of store brands.
        pageSize: kind === "packaged" ? 50 : MAX_ROWS,
      }),
    });
    if (!response.ok) {
      console.error(`[USDA] Search failed: HTTP ${response.status}`);
      return [];
    }
    const { foods = [] }: { foods?: UsdaFood[] } = await response.json();
    const rows = foods.map(toCandidate).filter((c) => c !== null);
    const ours = letters(brand);
    const isOurs = (c: Candidate) => ours !== "" && letters(c.brand).startsWith(ours);
    return [...rows.filter(isOurs), ...rows.filter((c) => !isOurs(c))].slice(0, MAX_ROWS);
  } catch (error) {
    console.error(`[USDA] Search failed: ${error instanceof Error ? error.name : "unknown error"}`);
    return [];
  }
}

function letters(text: string | null): string {
  return (text ?? "").toLowerCase().replace(/[^\p{L}\p{N}]/gu, "");
}
