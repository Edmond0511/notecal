import assert from "node:assert/strict";
import { test } from "node:test";
import { searchOpenFoodFacts } from "./open-food-facts.ts";

const irnBru = {
  code: "5000382111856",
  product_name: " IRN-BRU ",
  brands: ["xx:Barr", "xx:Irn-Bru"],
  product_quantity_unit: "ml",
  serving_quantity: 330,
  nutrition_data_per: "100ml",
  nutriments: {
    "energy-kcal_100g": 20,
    proteins_100g: 0.5,
    fat_100g: 0,
    carbohydrates_100g: 4.6,
    sugars_100g: 4.5,
    sodium_100g: 0.004,
  },
};

const biscuit = (changes = {}, nutriments = {}) => ({
  code: "123",
  product_name: "Biscuit",
  ...changes,
  nutriments: { "energy-kcal_100g": 480, ...nutriments },
});

const respond = (hits: unknown[]) => async () => Response.json({ hits });

test("maps a drink to a candidate per 100 ml", async () => {
  assert.deepEqual(await searchOpenFoodFacts("irn bru", respond([irnBru])), [
    {
      id: "off:5000382111856",
      tier: "community",
      name: "IRN-BRU",
      brand: "Barr, Irn-Bru",
      url: "https://world.openfoodfacts.org/product/5000382111856",
      basis: "100ml",
      macros: {
        kcal: 20,
        protein: 0.5,
        fat: 0,
        carbs: 4.6,
        fiber: undefined,
        sugar: 4.5,
        sodium: 4,
        potassium: undefined,
      },
      servingGrams: 330,
      portions: [],
    },
  ]);
});

test("falls back to 100 g and no serving when the data is silent", async () => {
  const [found] = await searchOpenFoodFacts("biscuit", respond([biscuit({ serving_quantity: 0 })]));
  assert.equal(found.basis, "100g");
  assert.equal(found.brand, null);
  assert.equal(found.servingGrams, null);
});

test("drops rows that are blank or impossible", async () => {
  const hits = [
    biscuit({ product_name: "  " }),
    biscuit({ product_name: undefined }),
    biscuit({ code: "1/../x" }),
    biscuit({}, { "energy-kcal_100g": undefined }),
    biscuit({}, { "energy-kcal_100g": 901 }),
    biscuit({}, { proteins_100g: 40, fat_100g: 40, carbohydrates_100g: 26 }),
    biscuit({ code: "456" }, { "energy-kcal_100g": 900 }),
  ];
  const found = await searchOpenFoodFacts("biscuit", respond(hits));
  assert.deepEqual(found.map((candidate) => candidate.id), ["off:456"]);
});

test("leaves out sodium entered in the wrong unit", async () => {
  const [found] = await searchOpenFoodFacts("biscuit", respond([biscuit({}, { sodium_100g: 523 })]));
  assert.equal(found.macros.kcal, 480);
  assert.equal(found.macros.sodium, undefined);
});

test("sends one identified request without search operators", async () => {
  const calls: { url: string; init?: RequestInit }[] = [];
  await searchOpenFoodFacts('McVitie\'s "Digestives" OR code:* (400g)', async (url, init) => {
    calls.push({ url: String(url), init });
    return Response.json({ hits: [] });
  });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, "https://search.openfoodfacts.org/search");
  assert.equal(new Headers(calls[0].init?.headers).get("user-agent"), "NoteCal/1.0");
  assert.equal(JSON.parse(String(calls[0].init?.body)).q, "mcvitie's digestives or code 400g");
});

test("skips the request when the query has no words", async () => {
  const fail = async () => assert.fail("should not fetch");
  assert.deepEqual(await searchOpenFoodFacts(" *:* ", fail), []);
});

test("returns nothing when the search fails, without logging the food", async (t) => {
  const warn = t.mock.method(console, "warn", () => {});
  let calls = 0;
  const failures: (typeof fetch)[] = [
    async () => (calls++, new Response("slow down", { status: 429 })),
    async () => (calls++, new Response("<html>")),
    async () => (calls++, Response.json({ errors: [] })),
    async () => {
      calls++;
      throw new DOMException("timed out searching biscuit", "TimeoutError");
    },
  ];
  for (const fetchFn of failures) assert.deepEqual(await searchOpenFoodFacts("biscuit", fetchFn), []);
  assert.equal(calls, 4);
  assert.equal(warn.mock.callCount(), 4);
  assert.ok(warn.mock.calls.every((call) => !String(call.arguments[0]).includes("biscuit")));
});
