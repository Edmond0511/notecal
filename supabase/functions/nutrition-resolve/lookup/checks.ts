import type { Candidate, LookupFood, Macros } from "./types.ts";

const ALCOHOL =
  /\b(alcoholic|wine|beer|lager|ale|stout|cider|vodka|gin|rum|whisky|whiskey|tequila|brandy|liqueur|champagne|prosecco|sake|margarita|martini|mojito|scotch|bourbon|cognac|sangria|mimosa|hard seltzer|bloody mary|pi(?:n\u0303?|ñ)a colada|daiquiri|moscow mule|old[- ]fashioned cocktail)s?\b|^old[- ]fashioned$/im;
const NOT_ALCOHOL = /(?<!hard )\b(root beer|ginger (ale|beer)|scotch (egg|bonnet|broth)|margarita pizza|bourbon chicken)s?\b/gi;

export function scale(c: Candidate, grams: number, count: number): Macros {
  const factor = c.basis === "item" ? count : grams / 100;
  const scaled: Macros = { kcal: 0, protein: 0, fat: 0, carbs: 0 };
  for (const key of Object.keys(c.macros) as (keyof Macros)[]) {
    const value = c.macros[key];
    if (value !== undefined) scaled[key] = value * factor;
  }
  return scaled;
}

function isPlainUsda({ tier, brand }: Candidate): boolean {
  return tier === "government" && !brand;
}

function macrosExplainKcal(c: Candidate, food: LookupFood): boolean {
  if (c.tier === "uk" || isPlainUsda(c)) return true;
  const { kcal, protein, fat, carbs, fiber = 0 } = c.macros;
  if (protein === undefined || fat === undefined || carbs === undefined) return true;
  const macroKcal = 4 * protein + 4 * carbs + 9 * fat;
  if (kcal > macroKcal && ALCOHOL.test(`${c.name}\n${food.name}`.replace(NOT_ALCOHOL, ""))) return true;
  const slack = Math.max(15, kcal * 0.2);
  return kcal <= macroKcal + slack && kcal >= macroKcal - 4 * fiber - slack;
}

export function accept(c: Candidate, food: LookupFood, scaled: Macros, closeTolerance?: number): boolean {
  const { kcal } = c.macros;
  if (!Number.isFinite(kcal) || kcal < 0) return false;
  if (c.basis === "100g" && kcal > 900) return false;
  if (!macrosExplainKcal(c, food)) return false;

  const tolerance = closeTolerance ?? (c.tier === "community" ? 0.25 : 0.6);
  const gap = scaled.kcal - food.estimate.kcal;
  // The guess for a plain food can be far too low. Dry pasta is over twice cooked, so 2 times is the limit.
  const above = isPlainUsda(c) && !food.brand && closeTolerance === undefined ? 1 : tolerance;
  return Math.abs(gap) <= Math.max(15, food.estimate.kcal * (gap > 0 ? above : tolerance));
}
