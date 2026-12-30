import assert from "node:assert/strict";
import { test } from "node:test";
import { accept, scale } from "./checks.ts";
import type { Candidate, LookupFood } from "./types.ts";

function candidate(fields: Partial<Candidate> & Pick<Candidate, "macros">): Candidate {
  return {
    id: "1",
    tier: "government",
    name: "Food",
    brand: null,
    url: "https://example.com/food",
    basis: "100g",
    servingGrams: null,
    portions: [],
    ...fields,
  };
}

function check(c: Candidate, estimateKcal: number, grams = 100, count = 1, name = "food"): boolean {
  const food: LookupFood = {
    name,
    brand: null,
    kind: "generic",
    query: name,
    amount: null,
    count,
    grams,
    estimate: { kcal: estimateKcal, protein: 0, fat: 0, carbs: 0 },
    brandDomain: null,
  };
  return accept(c, food, scale(c, grams, count));
}

test("scales 100g and 100ml by weight and leaves absent optional macros out", () => {
  const macros = { kcal: 200, protein: 10, fat: 8, carbs: 22, sodium: 300 };
  const expected = { kcal: 300, protein: 15, fat: 12, carbs: 33, sodium: 450 };
  assert.deepEqual(scale(candidate({ macros }), 150, 3), expected);
  assert.deepEqual(scale(candidate({ macros, basis: "100ml" }), 150, 3), expected);
});

test("scales 2 tacos from a 170 kcal item and leaves missing macros at 0", () => {
  const taco = candidate({ tier: "official", basis: "item", macros: { kcal: 170, protein: 8 } });
  assert.deepEqual(scale(taco, 156, 2), { kcal: 340, protein: 16, fat: 0, carbs: 0 });
  assert.equal(check(taco, 350, 156, 2), true);
});

test("accepts an official Big Mac", () => {
  const macros = { kcal: 580, protein: 25, fat: 34, carbs: 45 };
  assert.equal(check(candidate({ tier: "official", basis: "item", macros }), 590, 215), true);
});

test("rejects a community KIND bar of 100 kcal against 190", () => {
  const bar = candidate({ tier: "community", basis: "item", macros: { kcal: 100 } });
  assert.equal(check(bar, 190, 40), false);
});

test("allows official and government sources to be further off than community", () => {
  const macros = { kcal: 150 };
  assert.equal(check(candidate({ tier: "community", macros }), 100), false);
  assert.equal(check(candidate({ tier: "government", macros }), 100), true);
  assert.equal(check(candidate({ tier: "official", macros }), 100), true);
  assert.equal(check(candidate({ tier: "official", macros: { kcal: 161 } }), 100), false);
});

test("a plain USDA row may be up to twice a guess that was too low", () => {
  const steak = candidate({ name: "Beef, sirloin steak, grilled", macros: { kcal: 238 } });
  assert.equal(check(steak, 331, 225), true);
  assert.equal(check(steak, 267, 225), false);
  assert.equal(check(candidate({ name: "Pasta, dry", macros: { kcal: 371 } }), 158), false);
  assert.equal(check(candidate({ macros: { kcal: 39 } }), 100), false);
  assert.equal(check({ ...steak, brand: "Acme" }, 331, 225), false);
  for (const tier of ["official", "fatsecret", "community"] as const) assert.equal(check({ ...steak, tier }, 331, 225), false, tier);
  const food = { name: "steak", brand: null, kind: "generic", query: "steak", amount: null, count: 1, grams: 225, brandDomain: null,
    estimate: { kcal: 331, protein: 0, fat: 0, carbs: 0 } } as const;
  assert.equal(accept(steak, food, scale(steak, 225, 1), 0.35), false);
  assert.equal(accept(steak, { ...food, brand: "Applebee's" }, scale(steak, 225, 1)), false);
});

test("accepts alcohol only when kcal is above the macro sum", () => {
  const macros = { kcal: 85, protein: 0.1, fat: 0, carbs: 2.6 };
  assert.equal(check(candidate({ name: "Wine, table, red", macros }), 125, 150), true);
  assert.equal(check(candidate({ name: "Merlot", macros }), 125, 150, 1, "red wine"), true);
  assert.equal(check(candidate({ tier: "official", name: "Grape juice", macros }), 125, 150), false);
  assert.equal(check(candidate({ tier: "official", name: "Beer", macros: { ...macros, carbs: 40 } }), 85), false);
});

const checkedSources: Partial<Candidate>[] = [
  { tier: "government", brand: "Acme" },
  { tier: "official" },
  { tier: "fatsecret" },
  { tier: "community" },
];

test("rejects kJ read as kcal from every source but unbranded USDA rows", () => {
  const yogurt = { kcal: 406, protein: 9, fat: 5, carbs: 4 };
  const bigMac = { kcal: 2430, protein: 25, fat: 34, carbs: 45, fiber: 3 };
  for (const source of checkedSources) {
    assert.equal(check(candidate({ ...source, macros: yogurt }), 406), false);
    assert.equal(check(candidate({ ...source, basis: "item", macros: bigMac }), 2430), false);
  }
});

test("skips only the macro check for unbranded USDA rows", () => {
  const bran = { kcal: 216, protein: 15.6, fat: 4.25, carbs: 64.5 };
  assert.equal(check(candidate({ name: "Wheat bran, crude", macros: bran }), 216), true);
  assert.equal(check(candidate({ name: "Martini", macros: { kcal: 201, protein: 0, fat: 0, carbs: 0.2 } }), 201), true);
  assert.equal(check(candidate({ macros: bran }), 100), false);
  assert.equal(check(candidate({ macros: { ...bran, kcal: 901 } }), 901), false);
  for (const source of checkedSources) {
    assert.equal(check(candidate({ ...source, macros: bran }), 216), false);
  }
});

test("counts fibre as 0 to 4 kcal per gram", () => {
  const questBar = { kcal: 190, protein: 21, fat: 8, carbs: 22, fiber: 14 };
  const ketoBread = { kcal: 143, protein: 14, fat: 5, carbs: 32, fiber: 29 };
  for (const source of checkedSources) {
    assert.equal(check(candidate({ ...source, basis: "item", macros: questBar }), 190, 60), true);
    assert.equal(check(candidate({ ...source, macros: ketoBread }), 143), true);
    assert.equal(check(candidate({ ...source, macros: { ...ketoBread, fiber: 2 } }), 143), false);
    assert.equal(check(candidate({ ...source, macros: { ...ketoBread, kcal: 60 } }), 60), false);
    assert.equal(check(candidate({ ...source, macros: { ...ketoBread, kcal: 300 } }), 300), false);
  }
});

test("knows cocktails, but not soft drinks and foods that share their words", () => {
  const macros = { kcal: 200, protein: 0, fat: 0, carbs: 5 };
  const passes = (name: string) => check(candidate({ tier: "official", name, macros }), 200, 100, 1, name);
  const drinks = ["Margarita", "Martinis", "Mojito", "Scotch", "Bourbon", "Cognac", "Sangria", "Mimosa", "Mango Hard Seltzer",
    "Bloody Mary", "Pina Colada", "Piña Colada", "Pin\u0303a Colada", "Daiquiri", "Moscow Mule", "Old Fashioned",
    "Old-Fashioned Cocktail", "Gin and Ginger Ale", "Hard Root Beer"];
  for (const name of drinks) assert.equal(passes(name), true, name);
  const others = ["Seltzer", "Ginger Tea", "Ginger Ale", "Root Beer", "Ginger Beer", "Butterscotch", "Scotch Eggs",
    "Margarita Pizza", "Bourbon Chicken", "Old Fashioned Oats", "Old Fashioned Donut"];
  for (const name of others) assert.equal(passes(name), false, name);
});

test("ignores gaps of 15 kcal or less", () => {
  const vegemite = candidate({ tier: "community", basis: "item", macros: { kcal: 9 } });
  assert.equal(check(vegemite, 11, 5), true);
  assert.equal(check(candidate({ tier: "community", macros: { kcal: 15 } }), 0), true);
  assert.equal(check(candidate({ tier: "community", macros: { kcal: 16 } }), 0), false);
});

test("rejects impossible kcal", () => {
  for (const kcal of [NaN, Infinity, -1]) {
    assert.equal(check(candidate({ macros: { kcal } }), 0), false);
  }
  assert.equal(check(candidate({ macros: { kcal: 901 } }), 901), false);
  assert.equal(check(candidate({ macros: { kcal: 900 } }), 900), true);
});
