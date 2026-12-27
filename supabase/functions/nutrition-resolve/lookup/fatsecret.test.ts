import assert from "node:assert/strict";
import { test } from "node:test";
import { searchFatSecret } from "./fatsecret.ts";
import type { LookupFood } from "./types.ts";

const food: LookupFood = {
  name: "Chipotle Steak Bowl", brand: "Chipotle", kind: "restaurant", query: "chipotle steak bowl", amount: null, count: 1, grams: 510,
  estimate: { kcal: 600, protein: 38, fat: 20, carbs: 68 }, brandDomain: "chipotle.com",
};
const serving = { serving_id: "1", serving_description: "1 bowl", calories: "610", protein: "33", fat: "27", carbohydrate: "49" };
const row = { food_id: "77", food_name: "Steak Bowl", brand_name: "Chipotle Mexican Grill", servings: { serving } };
const find = (rows: unknown, wanted = food) => searchFatSecret(wanted, async () => ({ foods_search: { results: { food: rows } } }));

test("reads a restaurant item sold without a weight", async () => {
  const [bowl] = await find(row);
  assert.equal(bowl.id, "fs:77");
  assert.equal(bowl.basis, "item");
  assert.equal(bowl.macros.kcal, 610);
  assert.equal(bowl.servingName, "1 bowl");
});

test("keeps only rows of the same brand, and only unbranded rows for a plain dish", async () => {
  const rows = [row, { ...row, food_id: "78", brand_name: "Jersey Mike's" }, { ...row, food_id: "79", brand_name: undefined }];
  assert.deepEqual((await find(rows)).map(({ id }) => id), ["fs:77"]);
  assert.deepEqual((await find(rows, { ...food, brand: null })).map(({ id }) => id), ["fs:79"]);
});

test("scales a weighed serving to 100 g and ignores an impossible weight", async () => {
  const weighed = (amount: string) => ({ ...row, servings: { serving: { ...serving, metric_serving_amount: amount, metric_serving_unit: "g" } } });
  const [bowl] = await find(weighed("400"));
  assert.equal(bowl.basis, "100g");
  assert.equal(bowl.macros.kcal, 152.5);
  assert.equal((await find(weighed("1")))[0].basis, "item");
});

test("links only to FatSecret", async () => {
  const url = async (food_url: string) => (await find({ ...row, food_url }))[0].url;
  assert.equal(await url("https://foods.fatsecret.com/calories-nutrition/x"), "https://foods.fatsecret.com/calories-nutrition/x");
  assert.equal(await url("https://evil.example/x"), "https://foods.fatsecret.com/calories-nutrition/search?q=Steak%20Bowl");
});

test("a failed search finds nothing", async () => {
  assert.deepEqual(await searchFatSecret(food, async () => { throw new Error("down"); }), []);
  assert.deepEqual(await searchFatSecret(food, async () => ({})), []);
});
