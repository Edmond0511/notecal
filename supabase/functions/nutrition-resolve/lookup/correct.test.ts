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

async function run(answer: unknown, correction: Partial<Parameters<typeof correctFood>[0]> = {}, pages: Record<string, string> = {}) {
  const answers = [answer, { picks: [{ item: 0, ids: ["usda:7"], grams: 100 }] }];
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
    fetchPage: async (url) =>
      pages[url] === undefined ? null : { url, contentType: "text/html", body: new TextEncoder().encode(pages[url]) },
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

test("calories given in the feedback are kept, whatever changed", async () => {
  const foods = [{ ...fried, stated: { kcal: 230 } }];
  const feedback = "it was fried, label says 230 calories";
  const { data } = await run({ change: "food", foods }, { feedback });
  assert.deepEqual([data.item?.source, data.correctedMacros.kcal, data.correctedMacros.protein], ["USDA", 230, 11]);
  assert.match(data.reasoning?.confidenceAnalysis ?? "", /You gave the calories\./);
  for (const answer of [{ change: "numbers" }, { change: "amount", newAmount: 150 }]) {
    const { data } = await run({ ...answer, foods }, { feedback });
    assert.equal(data.correctedMacros.kcal, 230, answer.change);
    assert.match(data.reasoning?.confidenceAnalysis ?? "", /You gave the calories\./);
  }
  assert.equal((await run({ change: "food", foods }, { feedback: "it was fried" })).data.correctedMacros.kcal, 250);
});

test("a new restaurant item uses its own serving unless the feedback gives a weight", async () => {
  const pages = {
    "https://www.burgerhut.com/sitemap.xml": "<loc>https://www.burgerhut.com/menu/big-stack</loc>",
    "https://www.burgerhut.com/menu/big-stack": "<p>Per portion (200g) Per 100g Energy 400kcal 200kcal Fat 20g 10g</p>",
  };
  const stack = { ...fried, name: "Burger Hut Big Stack", brand: "Burger Hut", kind: "restaurant", brandDomain: "burgerhut.com", amount: "260g", grams: 260, macros: { ...macros, kcal: 450 } };
  for (const [feedback, qty, kcal] of [["it was a Big Stack", 200, 400], ["it was a Big Stack, 30g protein", 200, 400], ["it was a Big Stack, 260 g", 260, 520]] as const) {
    const { data } = await run({ change: "food", foods: [stack] }, { feedback }, pages);
    assert.deepEqual([data.item?.source, data.correctedQty, data.correctedMacros.kcal], ["brand", qty, kcal], feedback);
  }
  const two = { ...stack, amount: "400g", grams: 400, macros: { ...macros, kcal: 800 } };
  for (const [name, feedback, kcal] of [[stack.name, "try again", 800], [`${stack.name}, no cheese`, "no cheese", 1000]] as const) {
    const { data } = await run({ change: "food", foods: [{ ...two, name }] }, { label: stack.name, qty: 400, feedback }, pages);
    assert.deepEqual([data.correctedQty, data.correctedMacros.kcal], [400, kcal], feedback);
  }
});

test("a new amount with typed calories returns rounded numbers", async () => {
  const answer = { change: "amount", newAmount: 150, foods: [{ ...fried, stated: { kcal: 257 } }] };
  const { data } = await run(answer, { feedback: "150g, 257 calories" });
  assert.deepEqual(data.correctedMacros, { kcal: 257, protein: 12.8, fat: 5.1, carbs: 38.6 });
});
