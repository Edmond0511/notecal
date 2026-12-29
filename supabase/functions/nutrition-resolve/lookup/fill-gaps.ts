import { accept } from "./checks.ts";
import { wordKey } from "./official-page.ts";
import type { Match } from "./resolve.ts";
import type { Candidate, LookupFood, Macros } from "./types.ts";

const MAX_GAP = 0.1;
const MAX_GAP_KCAL = 15;

export function hasGaps({ candidate: { macros } }: Match, { stated = {} }: LookupFood): boolean {
  return (["protein", "fat", "carbs"] as const).some((key) => macros[key] === undefined && stated[key] === undefined);
}

/** Adds what the page lacks from the row that is provably the same item. `rows` already fit the brand. */
export function fillGaps(match: Match, food: LookupFood, rows: Candidate[]): Match {
  const page = match.candidate;
  const wanted = wordKey(food.name, food.brand);
  if (!food.brand || !wanted) return match;
  const kcal = page.macros.kcal * perItem(page, page.servingGrams);
  const same = rows.filter((row) => wordKey(row.name, food.brand) === wanted && accept(row, food, match.scaled)).map((row) => {
    const share = perItem(row, page.servingGrams || row.servingGrams);
    const rowKcal = row.macros.kcal * share;
    return { row, share, rowKcal, gap: Math.abs(rowKcal - kcal) };
  }).filter(({ gap }) => gap <= Math.max(MAX_GAP_KCAL, kcal * MAX_GAP)).sort((a, b) => a.gap - b.gap);

  for (const { row, share, rowKcal } of same) {
    // Between two tiny calorie counts, the ratio says nothing about the other nutrients.
    const fit = Math.min(kcal, rowKcal) < MAX_GAP_KCAL ? 1 : kcal / rowKcal;
    const factor = share * fit * match.scaled.kcal / kcal;
    const keys = (Object.keys(row.macros) as (keyof Macros)[]).filter((key) =>
      page.macros[key] === undefined && !(key in (food.stated ?? {})) && Number.isFinite(row.macros[key]));
    const added = Object.fromEntries(keys.map((key) => [key, row.macros[key]! * factor]));
    if (keys.length > 0) return { ...match, scaled: { ...match.scaled, ...added }, filled: { candidate: row, keys } };
  }
  return match;
}

function perItem({ basis }: Candidate, grams: number | null): number {
  return basis === "item" ? 1 : (grams ?? 0) / 100;
}
