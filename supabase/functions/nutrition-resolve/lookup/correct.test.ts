import assert from "node:assert/strict";
import { test } from "node:test";
import { correctFood } from "./correct.ts";

const macros = { kcal: 200, protein: 10, fat: 4, carbs: 30 };
const chicken = { label: "Grilled chicken", qty: 100, unit: "g", macros };
const fried = { name: "Fried chicken", kind: "generic", query: "chicken fried", amount: "100g", count: 1, grams: 100, macros: { ...macros, kcal: 260 }, confidence: 0.9 };
const row = {
  fdcId: 7, description: "Chicken, fried", dataType: "SR Legacy",
  foodNutrients: [[1008, 250], [1003, 12], [1004, 14], [1005, 20]].map(([nutrientId, value]) => ({ nutrientId, value })),
};

async function run(answer: unknown, correction: Partial<Parameters<typeof correctFood>[0]> = {}) {
  const answers = [answer, { picks: [{ item: 0, id: "usda:7", grams: 100 }] }];
  const prompts: string[] = [];
  let searches = 0;
  const { data, tokens } = await correctFood({ ...chicken, feedback: "it was off", ...correction }, {
    ask: async (_system, user) => {
      prompts.push(user);
      return { json: answers.shift(), tokens: 10 };
    },
    cache: { get: async () => null, set: async () => {} },
    usdaKey: "key",
    onSources: () => {},
    fetchFn: async () => {
      searches++;
      return Response.json({ foods: [row] });
    },
    fetchPage: async () => null,
  });
  return { data, tokens, prompts, searches };
}

test("a different food is looked up and comes with its own source", async () => {
  const { data, tokens, prompts } = await run({ change: "food", explanation: "Changed to fried.", foods: [fried] }, { feedback: "it was fried" });
  assert.match(prompts[0], /"feedback":"it was fried"/);
  assert.equal(data.item?.source, "USDA");
  assert.equal(data.correctedMacros.kcal, 250);
  assert.equal(data.correctedLabel, "Fried chicken");
  assert.match(data.reasoning?.confidenceAnalysis ?? "", /matched to “Chicken, fried”.*Counted as 100 g\./);
  assert.equal(tokens, 20);
});

test("a new amount scales the same numbers without a lookup", async () => {
  const { data, searches } = await run({ change: "amount", newAmount: 150, explanation: "Now 150 g.", foods: [fried] });
  assert.deepEqual(data.correctedMacros, { kcal: 300, protein: 15, fat: 6, carbs: 45 });
  assert.equal(data.correctedLabel, "Grilled chicken");
  assert.equal(data.correctedQty, 150);
  assert.equal(data.item, undefined);
  assert.equal(data.confidence, undefined);
  assert.equal(searches, 0);
  assert.equal((await run({ change: "amount", newAmount: "150 g", foods: [fried] })).data.correctedQty, 150);
  await assert.rejects(run({ change: "amount", newAmount: 0, foods: [fried] }), /malformed amount/);
});

test("new numbers keep the name and are marked as an estimate", async () => {
  const { data, searches } = await run({ change: "numbers", explanation: "Raised.", foods: [fried] });
  assert.equal(data.item?.source, "ai-estimate");
  assert.equal(data.item?.label, "Grilled chicken");
  assert.equal(data.confidence, 0.8);
  assert.match(data.reasoning?.confidenceAnalysis ?? "", /changed to fit your feedback/);
  assert.equal(data.correctedMacros.kcal, 260);
  assert.equal(searches, 0);
});

test("unclear feedback changes nothing and asks for more", async () => {
  const { data } = await run({ change: "unclear", explanation: "Say which food it was. https://x.com" });
  assert.equal(data.needsDetail, true);
  assert.deepEqual(data.correctedMacros, macros);
  assert.doesNotMatch(data.explanation, /https/);
});
