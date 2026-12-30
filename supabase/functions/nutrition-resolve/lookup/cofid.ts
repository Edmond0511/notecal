import { COFID_ROWS } from "./cofid-data.ts";
import type { Candidate, Macros } from "./types.ts";

const PAGE = "https://www.gov.uk/government/publications/composition-of-foods-integrated-dataset-cofid";
const NUTRIENTS: (keyof Macros)[] = ["kcal", "protein", "fat", "carbs", "fiber", "sugar", "sodium", "potassium"];
const MAX_ROWS = 8;
const UK_WORDS: Record<string, string> = {
  oatmeal: "porridge", hummus: "houmous", pita: "pitta", dry: "raw", uncooked: "raw", cooked: "boiled", eggplant: "aubergine",
  zucchini: "courgette", shrimp: "prawn", arugula: "rocket", cilantro: "coriander", ground: "mince", minced: "mince", toasted: "toast",
};
const UK_PHRASES: [RegExp, string][] = [[/\bchick peas?\b/g, "chickpea"], [/\bwhole wheat\b/g, "wholemeal"], [/\b(scallion|green onion)s?\b/g, "spring onion"]];

const rows = COFID_ROWS.split("\n").map((line) => {
  const [code, unit, name, ...values] = line.split("\t");
  return { code, unit, name, values, words: new Set(words(name)) };
});
const uses = new Map<string, number>();
for (const row of rows) for (const word of row.words) uses.set(word, (uses.get(word) ?? 0) + 1);

/** The UK government's food table. It ships with the function, so a search takes no request. */
export function searchCofid(query: string): Candidate[] {
  // Rare words such as "tikka" say more than "cooked".
  const wanted = [...new Set(words(query))].map((word) => [word, Math.log(rows.length / (uses.get(word) ?? Infinity))] as const).filter(([, weight]) => weight > 0);
  return rows
    .map((row) => ({ row, score: wanted.reduce((sum, [word, weight]) => sum + (row.words.has(word) ? weight : 0), 0) - row.words.size * 0.2 }))
    .filter(({ score }) => score > 1)
    .sort((a, b) => b.score - a.score)
    .slice(0, MAX_ROWS)
    .map(({ row }) => toCandidate(row));
}

function words(text: string): string[] {
  const plain = UK_PHRASES.reduce((said, [us, uk]) => said.replace(us, uk), text.normalize("NFD").toLowerCase().replace(/\p{M}/gu, ""));
  return (plain.match(/[a-z0-9]{2,}/g) ?? []).map((word) => UK_WORDS[word] ?? word).map(singular);
}

function singular(word: string): string {
  return word.length > 3 ? word.replace(/ies$/, "y").replace(/(?<=o|ch|sh|x|ss)es$|(?<!s)s$/, "") : word;
}

function toCandidate({ code, unit, name, values }: (typeof rows)[number]): Candidate {
  const known = NUTRIENTS.flatMap((key, i) => values[i] ? [[key, Number(values[i])]] : []);
  return {
    id: `uk:${code}`,
    tier: "uk",
    name,
    brand: null,
    url: PAGE,
    basis: unit === "ml" ? "100ml" : "100g",
    macros: Object.fromEntries(known) as Candidate["macros"],
    servingGrams: null,
    portions: [],
  };
}
