import assert from "node:assert/strict";
import { test } from "node:test";
import { type Answer, answerCache } from "./answer-cache.ts";
import type { Item } from "./resolve.ts";

const DAY_MS = 24 * 60 * 60 * 1000;
const USDA = "[USDA FoodData Central](https://fdc.nal.usda.gov/food-details/1/nutrients)";
const FATSECRET = "[FatSecret](https://foods.fatsecret.com/calories-nutrition/search?q=egg)";

interface Row {
  key: string;
  value: Answer;
  expires_at: string;
  created_at: string;
}

function fakeDatabase() {
  const rows = new Map<string, Row>();
  const client = {
    from: (table: string) => {
      assert.equal(table, "lookup_answer_cache");
      return {
        select: () => ({
          eq: (_column: string, key: string) => ({
            maybeSingle: async () => ({ data: rows.get(key) ?? null, error: null }),
          }),
        }),
        upsert: async (row: Row) => {
          rows.set(row.key, row);
          return { error: null };
        },
        delete: () => ({
          lte: async (column: string, time: string) => {
            assert.equal(column, "expires_at");
            for (const [key, row] of rows) if (Date.parse(row.expires_at) <= Date.parse(time)) rows.delete(key);
            return { error: null };
          },
        }),
      };
    },
  };
  return { rows, cache: answerCache(client) };
}

function answer(source: Item["source"] = "USDA", dataSource = USDA): Answer {
  const macros = { kcal: 143, protein: 12.6, fat: 9.5, carbs: 0.7 };
  return {
    items: [{
      label: "Egg",
      source,
      qty: 100,
      unit: "g",
      confidence: 0.9,
      macros,
      reasoning: {
        interpretation: "",
        assumptions: [],
        portionNotes: "",
        dataSource,
        confidenceExplanation: "",
        confidenceAnalysis: "",
      },
      commonPortions: [],
    }],
    totals: macros,
    mealName: "Eggs",
  };
}

test("shares an answer between texts that differ only in case and spaces", async () => {
  const { rows, cache } = fakeDatabase();
  assert.equal(await cache.get("2 eggs"), null);
  await cache.set("2 Eggs ", answer());
  assert.deepEqual(await cache.get("2  eggs"), answer());
  assert.equal(await cache.get("3 eggs"), null);
  await cache.set("2  eggs", answer());
  assert.equal(rows.size, 1);
});

for (const [tablespoon, teaspoon] of [
  ["1 T olive oil", "1 t olive oil"],
  ["1T olive oil", "1t olive oil"],
  ["½ T. honey", "½ t. honey"],
  ["butter 2 T", "butter 2 t"],
]) {
  test(`keeps "${tablespoon}" apart from "${teaspoon}"`, async () => {
    const { cache } = fakeDatabase();
    await cache.set(tablespoon, answer());
    assert.equal(await cache.get(teaspoon), null);
    assert.deepEqual(await cache.get(tablespoon.replace("o", "O")), answer());
  });
}

for (const [text, same] of [
  ["2 Boiled EGGS", "2 boiled eggs"],
  ["2 TACOS", "2 tacos"],
  ["1 T-bone steak", "1 t-bone steak"],
  ["ICED T", "iced t"],
]) {
  test(`shares an answer between "${text}" and "${same}"`, async () => {
    const { cache } = fakeDatabase();
    await cache.set(text, answer());
    assert.deepEqual(await cache.get(same), answer());
  });
}

test("skips texts over 80 characters", async () => {
  const { rows, cache } = fakeDatabase();
  await cache.set("a".repeat(81), answer());
  assert.equal(rows.size, 0);
  assert.equal(await cache.get("a".repeat(81)), null);
  await cache.set("a".repeat(80), answer());
  assert.deepEqual(await cache.get("a".repeat(80)), answer());
});

test("treats an expired row as a miss", async () => {
  const { rows, cache } = fakeDatabase();
  await cache.set("2 eggs", answer());
  const [row] = rows.values();
  row.expires_at = new Date(Date.now() - 1000).toISOString();
  assert.equal(await cache.get("2 eggs"), null);
});

test("keeps an answer for 30 days", async () => {
  const { rows, cache } = fakeDatabase();
  await cache.set("2 eggs", answer());
  const [row] = rows.values();
  assert.equal(Date.parse(row.expires_at) - Date.parse(row.created_at), 30 * DAY_MS);
  assert.ok(Math.abs(Date.now() - Date.parse(row.created_at)) < 1000);
});

test("deletes expired rows on write", async () => {
  const { rows, cache } = fakeDatabase();
  await cache.set("2 eggs", answer());
  const [old] = rows.values();
  old.expires_at = new Date(Date.now() - 1000).toISOString();
  await cache.set("3 eggs", answer());
  await cache.set("4 eggs", answer());
  assert.equal(rows.size, 2);
  assert.ok(!rows.has(old.key));
});

const PRIVATE = "call Sam about biopsy results";
const [egg] = answer().items;
const estimate: Item = { ...egg, source: "ai-estimate" };

for (const [name, value] of [
  ["a line that is not food", { ...answer(), items: [{ ...estimate, label: PRIVATE, confidence: 0 }] }],
  ["an AI estimate among matched items", { ...answer(), items: [egg, estimate, egg] }],
  ["a matched item with confidence 0", { ...answer(), items: [{ ...egg, confidence: 0 }] }],
  ["an item without a source", { ...answer(), items: [{ ...egg, source: undefined }] }],
  ["no items", { ...answer(), items: [] }],
  ["FatSecret as the source", answer("FatSecret", FATSECRET)],
  ["FatSecret as another source or for filled gaps", answer("brand", `[a.com](https://a.com/) ${FATSECRET}`)],
  ["FatSecret in a later item", { ...answer(), items: [...answer().items, ...answer("FatSecret", FATSECRET).items] }],
] as const) {
  test(`skips an answer with ${name}`, async () => {
    const { rows, cache } = fakeDatabase();
    await cache.set(PRIVATE, value as Answer);
    assert.equal(rows.size, 0);
  });
}

test("never throws on a malformed answer", async (t) => {
  const warn = t.mock.method(console, "warn", () => {});
  const { rows, cache } = fakeDatabase();
  const malformed = [null, {}, { items: [null] }, { items: [{ ...egg, reasoning: undefined }] }];
  for (const value of malformed) await cache.set(PRIVATE, value as unknown as Answer);
  assert.equal(rows.size, 0);
  assert.deepEqual(warn.mock.calls.map(({ arguments: args }) => args), malformed.map(() => ["answerCache: write failed"]));
});

test("stores only a hash of the typed text", async () => {
  const { rows, cache } = fakeDatabase();
  await cache.set("2 Eggs for Sam", answer());
  const [row] = rows.values();
  assert.deepEqual(Object.keys(row).sort(), ["created_at", "expires_at", "key", "value"]);
  assert.match(row.key, /^[0-9a-f]{64}$/);
  assert.doesNotMatch(JSON.stringify(row), /for sam/i);
});

test("survives a failing database without logging the typed text", async (t) => {
  const warn = t.mock.method(console, "warn", () => {});
  const failed = async () => ({ data: null, error: new Error("down: 2 eggs") });
  const returnsError = answerCache({
    from: () => ({ select: () => ({ eq: () => ({ maybeSingle: failed }) }), upsert: failed }),
  });
  const throws = answerCache({
    from: () => {
      throw new Error("down: 2 eggs");
    },
  });
  for (const cache of [returnsError, throws]) {
    assert.equal(await cache.get("2 eggs"), null);
    await cache.set("2 eggs", answer());
  }
  assert.deepEqual(warn.mock.calls.map(({ arguments: args }) => args), [
    ["answerCache: read failed"],
    ["answerCache: write failed"],
    ["answerCache: read failed"],
    ["answerCache: write failed"],
  ]);
});
