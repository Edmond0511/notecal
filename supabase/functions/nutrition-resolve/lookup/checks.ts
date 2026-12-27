import type { Candidate, LookupFood, Macros } from "./types.ts";

const ALCOHOL =
  /\b(alcoholic|wine|beer|lager|ale|stout|cider|vodka|gin|rum|whisky|whiskey|tequila|brandy|liqueur|champagne|prosecco|sake)s?\b/i;

export function scale(c: Candidate, grams: number, count: number): Macros {
  const factor = c.basis === "item" ? count : grams / 100;
  const scaled: Macros = { kcal: 0, protein: 0, fat: 0, carbs: 0 };
  for (const key of Object.keys(c.macros) as (keyof Macros)[]) {
    const value = c.macros[key];
    if (value !== undefined) scaled[key] = value * factor;
  }
  return scaled;
}

function macrosExplainKcal(c: Candidate, food: LookupFood): boolean {
  const { kcal, protein, fat, carbs } = c.macros;
  if (protein === undefined || fat === undefined || carbs === undefined) return true;
  const macroKcal = 4 * protein + 4 * carbs + 9 * fat;
  if (kcal > macroKcal && ALCOHOL.test(`${c.name} ${food.name}`)) return true;
  return Math.abs(macroKcal - kcal) <= Math.max(15, kcal * 0.2);
}

export function accept(c: Candidate, food: LookupFood, scaled: Macros, closeTolerance?: number): boolean {
  const { kcal } = c.macros;
  if (!Number.isFinite(kcal) || kcal < 0) return false;
  if (c.basis === "100g" && kcal > 900) return false;
  if (!macrosExplainKcal(c, food)) return false;

  const tolerance = closeTolerance ?? (c.tier === "community" ? 0.25 : 0.6);
  const gap = Math.abs(scaled.kcal - food.estimate.kcal);
  return gap <= Math.max(15, food.estimate.kcal * tolerance);
}
