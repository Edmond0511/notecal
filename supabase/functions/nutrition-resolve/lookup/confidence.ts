import type { Candidate, LookupFood, Macros, Stated } from "./types.ts";

export const MATCH_FLOOR = 0.9;
export const COMMUNITY_SCORE = 0.85;
export const UNSURE_CAP = 0.8;
export const UNRATED = 0.6;
const MAIN = ["protein", "fat", "carbs"] as const;
const MINOR = ["fiber", "sugar", "sodium", "potassium"] as const;

export interface Reasons {
  /** Null when the entry was a photo. */
  entry: string | null;
  food: LookupFood;
  /** The AI's own rating. Null when it gave none. */
  rating: number | null;
  /** Total counted, in g, or in ml for water. */
  qty: number;
  isWater: boolean;
  isFood: boolean;
  match: {
    candidate: Candidate;
    source: string;
    isGeneral: boolean;
    isClose: boolean;
    filled?: { candidate: Candidate; keys: (keyof Macros)[] };
    /** Other providers with this food. `agrees` means about the same calories. */
    others: { name: string; agrees: boolean }[];
  } | null;
}

/** What the score rests on, a blank line, then how it was set. The app shows the second part in grey. */
export function confidenceAnalysis(reasons: Reasons): string {
  if (!reasons.isFood) return "This was not recognized as a food, so nothing was counted.\n\nWrite the name of a food to get its numbers.";
  const facts = [numbers(reasons), given(reasons.food.stated), portion(reasons)];
  const score = [scoring(reasons), improvement(reasons)];
  return [facts, score].map((sentences) => sentences.filter(Boolean).join(" ")).join("\n\n");
}

function numbers({ food, isWater, match }: Reasons): string {
  if (isWater) return "Plain water has no calories.";
  if (!match && Object.keys(food.stated ?? {}).length === 4) return "";
  if (!match) return "No database match was used, so the AI estimated these numbers.";
  const { candidate, source, isGeneral, isClose, filled, others } = match;
  const agreeing = others.filter(({ agrees }) => agrees).map(({ name }) => name);
  const row = `${quoted(candidate)} in ${source}`;
  const isMissing = (key: keyof Macros) => candidate.macros[key] === undefined && !(key in (food.stated ?? {})) && !filled?.keys.includes(key);
  const missing = [...MAIN, ...(filled ? MINOR : [])].filter(isMissing);
  const origin = candidate.tier === "official"
    ? `The numbers come from the official page on ${source}.`
    : isGeneral
    ? `These are not numbers from ${food.brand}. They were matched to ${row}.`
    : `The numbers ${isClose ? "come from the closest match," : "were matched to"} ${row}${candidate.tier === "community" ? ", which anyone can edit" : ""}.`;
  return [
    origin,
    agreeing.length > 0 && `${agreeing.join(" and ")} ${agreeing.length > 1 ? "list" : "lists"} about the same calories${food.stated?.kcal === undefined ? "" : " as this match"}.`,
    // No number: the two servings may not be the same size.
    ...others.map(({ name, agrees }) => !agrees && `${name} also lists this food, but its calories may differ.`),
    filled && `The ${joined([...MAIN, ...MINOR].filter((key) => filled.keys.includes(key)))} came from ${quoted(filled.candidate)} in FatSecret.`,
    missing.length > 0 && `The AI estimated the ${joined(missing)}.`,
  ].filter(Boolean).join(" ");
}

function quoted({ name }: Candidate): string {
  return `“${name.replace(/\s+/g, " ").trim().slice(0, 80)}”`;
}

export function given(stated: Stated = {}): string {
  const names = Object.keys(stated).map((key) => key === "kcal" ? "calories" : key);
  return names.length > 0 ? `You gave the ${joined(names)}.` : "";
}

function joined(names: string[]): string {
  return names.join(", ").replace(/, (\w+)$/, " and $1");
}

function portion({ entry, food, qty, isWater, match }: Reasons): string {
  const total = `${qty} ${isWater ? "ml" : "g"}`;
  if (entry === null) return `The portion was judged from the photo, about ${total}.`;
  if (match?.candidate.basis === "item") return `Counted as ${food.count} ${food.count === 1 ? "item" : "items"}.`;
  if (!food.amount && isFixed(food)) return `Counted as ${food.count} ${food.count === 1 ? "item" : "items"}, ${total}.`;
  if (!food.amount) return `You gave no amount, so ${total} was assumed.`;
  return entry.toLowerCase().includes(food.amount.toLowerCase()) ? `The amount you wrote was counted as ${total}.` : `Counted as ${total}.`;
}

function scoring({ entry, food, rating, match }: Reasons): string {
  const rated = rating === null
    ? `The AI gave no rating, so this started at ${percent(UNRATED)}.`
    : `The AI rated this ${percent(rating)}.`;
  if (entry === null) return `${rated} Photos never score above ${percent(UNSURE_CAP)}.`;
  if (!match) return rating === null ? rated : `The AI rated its own estimate ${percent(rating)}.`;
  if (match.isGeneral) return `${rated} Without the brand's own numbers, the score stops at ${percent(UNSURE_CAP)}.`;
  if (match.isClose) return `${rated} A close match never scores above ${percent(UNSURE_CAP)}.`;
  if (match.candidate.tier === "community" || match.candidate.tier === "fatsecret") return `Matches in ${match.source} always score ${percent(COMMUNITY_SCORE)}.`;
  if (rating !== null && rating > MATCH_FLOOR) return rated;
  const isAssumed = !food.amount && !isFixed(food) && match.candidate.basis !== "item";
  return `A match like this scores at least ${percent(MATCH_FLOOR)}${isAssumed ? ", even when the amount is assumed" : ""}.`;
}

function improvement({ entry, food, isWater, match }: Reasons): string {
  if (isWater) return "";
  if (entry === null) return "Typing the food with its weight can score higher.";
  if (food.kind === "packaged" && (!match || match.isGeneral || match.candidate.tier === "community")) {
    return "Scanning the barcode scores 95%.";
  }
  if (food.kind === "restaurant" && (!match || match.isGeneral)) return "Picking the item in food search scores 95%.";
  if (!match && food.kind === "dish") return `Next time, add the ${food.amount ? "" : "weight and "}main ingredients.`;
  return food.amount || isFixed(food) || match?.candidate.basis === "item" ? "" : "Next time, add the weight.";
}

/** Sold in a set size, so nobody weighs it. */
function isFixed({ kind }: LookupFood): boolean {
  return kind === "restaurant" || kind === "packaged";
}

function percent(score: number): string {
  return `${Math.round(score * 100)}%`;
}
