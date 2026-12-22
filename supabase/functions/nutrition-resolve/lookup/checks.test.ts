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

test("accepts alcohol only when kcal is above the macro sum", () => {
  const macros = { kcal: 85, protein: 0.1, fat: 0, carbs: 2.6 };
  assert.equal(check(candidate({ name: "Wine, table, red", macros }), 125, 150), true);
  assert.equal(check(candidate({ name: "Merlot", macros }), 125, 150, 1, "red wine"), true);
  assert.equal(check(candidate({ name: "Grape juice", macros }), 125, 150), false);
  assert.equal(check(candidate({ name: "Beer", macros: { ...macros, carbs: 40 } }), 85), false);
});

test("rejects kJ read as kcal", () => {
  const chocolate = { kcal: 2240, protein: 7.7, fat: 30, carbs: 59 };
  assert.equal(check(candidate({ macros: chocolate }), 2240), false);
  const bigMac = { kcal: 2430, protein: 25, fat: 34, carbs: 45 };
  assert.equal(check(candidate({ basis: "item", macros: bigMac }), 2430), false);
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
