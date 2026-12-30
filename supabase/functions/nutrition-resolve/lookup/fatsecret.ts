import { type NormalizedServing, normalizeServings } from "../../_shared/fatsecret.ts";
import type { Candidate, LookupFood, Macros } from "./types.ts";

export type FatSecretSearch = (query: string) => Promise<any>;

// www.fatsecret.com refuses our requests, so its icon never loads.
const SITE = "https://foods.fatsecret.com/";
const TIMEOUT_MS = 4000;
const MAX_ROWS = 12;

export async function searchFatSecret(food: LookupFood, search: FatSecretSearch): Promise<Candidate[]> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error("timed out")), TIMEOUT_MS);
  });
  try {
    const data = await Promise.race([search(food.brand ? food.name : food.query), late]);
    const rows = [data?.foods_search?.results?.food ?? []].flat();
    return rows.filter((row) => fitsBrand(row.brand_name, food.brand)).flatMap((row) => toCandidate(row) ?? []).slice(0, MAX_ROWS);
  } catch (error) {
    console.error(`[FatSecret] Search failed: ${error instanceof Error ? error.message.slice(0, 100) : "unknown error"}`);
    return [];
  } finally {
    clearTimeout(timer);
  }
}

// FatSecret says "Chipotle Mexican Grill" where a person writes "Chipotle".
function fitsBrand(rowBrand: unknown, brand: string | null): boolean {
  const [theirs, ours] = [letters(rowBrand), letters(brand)];
  if (!theirs || !ours) return theirs === ours;
  return theirs.startsWith(ours) || ours.startsWith(theirs);
}

export function letters(text: unknown): string {
  return typeof text === "string" ? text.normalize("NFD").toLowerCase().replace(/[^\p{L}\p{N}]/gu, "") : "";
}

function toCandidate(row: any): Candidate | null {
  const servings = normalizeServings(row);
  const weighed = servings.filter(hasRealWeight);
  const main = weighed[0] ?? servings[0];
  if (!main || !/^\d+$/.test(String(row.food_id))) return null;
  const grams = weighed.length > 0 ? main.metricAmount! : null;
  return {
    id: `fs:${row.food_id}`,
    tier: "fatsecret",
    name: String(row.food_name),
    brand: row.brand_name || null,
    url: pageUrl(row),
    basis: grams ? "100g" : "item",
    macros: grams ? per100(main.macros, grams) : main.macros,
    servingGrams: grams,
    servingName: main.description,
    portions: weighed.map((s) => ({ label: s.description, grams: s.metricAmount! })),
  };
}

// Some rows give a whole bowl as 1 g.
function hasRealWeight({ metricAmount, macros }: NormalizedServing): boolean {
  return !!metricAmount && macros.kcal / metricAmount <= 9;
}

function per100(macros: Macros, grams: number): Macros {
  return Object.fromEntries(Object.entries(macros).map(([key, value]) => [key, value * 100 / grams])) as unknown as Macros;
}

function pageUrl(row: any): string {
  const url = String(row.food_url ?? "");
  return url.startsWith(SITE) ? url : `${SITE}calories-nutrition/search?q=${encodeURIComponent(String(row.food_name))}`;
}
