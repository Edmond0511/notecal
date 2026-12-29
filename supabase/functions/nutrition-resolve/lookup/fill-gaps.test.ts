import assert from "node:assert/strict";
import { test } from "node:test";
import { fillGaps, hasGaps } from "./fill-gaps.ts";
import type { Match } from "./resolve.ts";
import type { Candidate, LookupFood } from "./types.ts";

const food: LookupFood = {
  name: "Burger Hut Big Stack", brand: "Burger Hut", kind: "restaurant", query: "big stack", amount: null, count: 2, grams: 400,
  estimate: { kcal: 1150, protein: 50, fat: 60, carbs: 100 }, brandDomain: "burgerhut.com", stated: {},
};
const page: Candidate = {
  id: "page:x", tier: "official", name: food.name, brand: food.brand, url: "https://www.burgerhut.com/x", basis: "item",
  macros: { kcal: 550, protein: 26 }, servingGrams: null, portions: [],
};
const row: Candidate = {
  id: "fs:1", tier: "fatsecret", name: "Big Stack", brand: "Burger Hut", url: "https://foods.fatsecret.com/x", basis: "item",
  macros: { kcal: 500, protein: 25, fat: 28, carbs: 40, sodium: 900 }, servingGrams: null, portions: [],
};
const match: Match = { candidate: page, grams: 400, scaled: { kcal: 1100, protein: 52, fat: 0, carbs: 0 } };
const round = (value?: number) => value && Math.round(value * 10) / 10;
const fill = (rows: Partial<Candidate>[], changes: Partial<LookupFood> = {}, start = match) => {
  const { filled, scaled } = fillGaps(start, { ...food, ...changes }, rows.map((change) => ({ ...row, ...change })));
  return { id: filled?.candidate.id, keys: filled?.keys, values: [scaled.protein, scaled.fat, scaled.carbs, scaled.sodium].map(round) };
};

test("fills only what the page lacks, scaled to its calories", () => {
  assert.deepEqual(fill([{}]), { id: "fs:1", keys: ["fat", "carbs", "sodium"], values: [52, 61.6, 88, 1980] });
  assert.deepEqual(fill([{}], { stated: { fat: 50 } }).keys, ["carbs", "sodium"]);
});

test("a row must be the same item", () => {
  for (const name of ["Big Stack with Cheese", "Stack", "Double Big Stack", ""]) assert.equal(fill([{ name }]).id, undefined, name);
  assert.equal(fill([{ name: "Big Stacks®" }]).id, "fs:1");
  assert.equal(fill([{}], { name: "Big Stack", brand: null }).id, undefined);
  assert.equal(fill([{ name: "寿司" }], { name: "拉面" }).id, undefined);
  for (const [kcal, id] of [[494, undefined], [495, "fs:1"], [605, "fs:1"], [606, undefined]] as const) {
    assert.equal(fill([{ macros: { ...row.macros, kcal } }]).id, id, `${kcal} kcal`);
  }
});

test("the closest calories win, and a row whose macros cannot be right is passed over", () => {
  const near = { id: "fs:2", macros: { ...row.macros, kcal: 540 } };
  assert.equal(fill([{}, near]).id, "fs:2");
  assert.equal(fill([{}, { ...near, macros: { kcal: 540, protein: 25, fat: 0, carbs: 0 } }]).id, "fs:1");
});

test("compares the same amount when a weight is known", () => {
  const weighed: Partial<Candidate> = { basis: "100g", macros: { kcal: 275, protein: 13, fat: 15, carbs: 22 }, servingGrams: 100 };
  assert.equal(fill([weighed]).id, undefined);
  assert.equal(fill([{ ...weighed, servingGrams: 200 }]).id, "fs:1");
  const heavy = { ...page, servingGrams: 200 };
  assert.deepEqual(fill([weighed], {}, { ...match, candidate: heavy }).values, [52, 60, 88, undefined]);
  const part = { ...heavy, basis: "100g" as const, macros: { kcal: 275, protein: 13 } };
  const eaten = { candidate: part, grams: 100, scaled: { kcal: 275, protein: 13, fat: 0, carbs: 0 } };
  const quarter = { estimate: { ...food.estimate, kcal: 275 } };
  assert.deepEqual(fill([weighed], quarter, eaten).values, [13, 15, 22, undefined]);
  assert.deepEqual(fill([{}], quarter, eaten).values, [13, 15.4, 22, 495]);
});

test("tiny calorie counts do not multiply the other nutrients", () => {
  const drink = { ...match, candidate: { ...page, macros: { kcal: 15 } }, scaled: { kcal: 30, protein: 0, fat: 0, carbs: 0 } };
  const estimate = { kcal: 30, protein: 0, fat: 0, carbs: 7 };
  for (const kcal of [0, 1]) assert.deepEqual(fill([{ macros: { kcal, protein: 0, fat: 0, carbs: 1, sodium: 40 } }], { estimate }, drink).values, [0, 0, 2, 80]);
});

test("a page has gaps only for a macro that nobody gave", () => {
  assert.equal(hasGaps(match, food), true);
  assert.equal(hasGaps(match, { ...food, stated: { fat: 1, carbs: 2 } }), false);
  assert.equal(hasGaps({ ...match, candidate: { ...page, macros: row.macros } }, food), false);
});
