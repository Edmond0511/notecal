import assert from "node:assert/strict";
import { test } from "node:test";
import { searchCofid } from "./cofid.ts";

test("finds the UK row for foods and dishes USDA lacks", () => {
  const cases = [
    ["rice basmati dry uncooked", "Rice, white, basmati, raw"],
    ["chicken tikka masala", "Curry, chicken tikka masala, retail, reheated"],
    ["doner kebab in pita bread with salad", "Doner kebab in pitta bread with salad"],
    ["spaghetti bolognese cooked", "Spaghetti bolognese, homemade"],
    ["oatmeal cooked with whole milk", "Porridge, made with whole milk"],
    ["broccoli steamed", "Broccoli, green, boiled in unsalted water"],
    ["Guinness Draught stout beer", "Stout, Guinness"],
    ["Vegemite yeast extract spread", "Yeast extract"],
    ["cheese pizza slice", "Pizza, cheese and tomato, retail"],
    ["banana raw", "Bananas, flesh only"],
    ["peach raw", "Peaches, raw, flesh and skin"],
    ["strawberry raw", "Strawberries, raw"],
    ["white rice cooked", "Rice, white, long grain, boiled in unsalted water"],
    ["hummus", "Houmous"],
    ["chickpeas canned", "Beans, chick peas, canned, re-heated, drained"],
    ["whole wheat bread", "Bread, wholemeal"],
    ["scallions raw", "Spring onions"],
    ["white toast", "Bread, white, toasted"],
  ];
  for (const [query, name] of cases) {
    const names = searchCofid(query).map((c) => c.name);
    assert.ok(names.some((found) => found.startsWith(name)), `${query}: ${names.join(" ; ")}`);
    assert.ok(names.length <= 8);
  }
});

test("reads a row per 100 g, a drink per 100 ml, and leaves unknown nutrients out", () => {
  const curry = searchCofid("chicken tikka masala")[0];
  assert.equal(curry.basis, "100g");
  assert.equal(curry.macros.kcal, 156);
  assert.equal(curry.tier, "uk");
  assert.match(curry.id, /^uk:\d+-\d+$/);
  assert.equal(searchCofid("Guinness stout")[0].basis, "100ml");
  for (const { macros } of searchCofid("chicken")) for (const value of Object.values(macros)) assert.ok(Number.isFinite(value));
});

test("a food it does not have gives nothing", () => {
  for (const query of ["", "?!", "zzz qqq"]) assert.deepEqual(searchCofid(query), []);
});
