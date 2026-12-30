import assert from "node:assert/strict";
import { test } from "node:test";
import { searchUsda } from "./usda.ts";

const respondWith = (foods: unknown[]): typeof fetch => async () => Response.json({ foods });
const kcal = { nutrientId: 1008, value: 39 };

const banana = {
  fdcId: 2709224,
  description: "Banana, raw",
  dataType: "Survey (FNDDS)",
  foodNutrients: [
    { nutrientId: 1003, value: 0.74 },
    { nutrientId: 1004, value: 0.28 },
    { nutrientId: 1005, value: 22.71 },
    { nutrientId: 1008, value: 97 },
    { nutrientId: 1079, value: 1.7 },
    { nutrientId: 2000, value: 15.8 },
    { nutrientId: 1093, value: 0 },
    { nutrientId: 1092, value: 326 },
  ],
  foodMeasures: [
    { disseminationText: "1 cup, mashed", gramWeight: 225 },
    { disseminationText: "1 banana", gramWeight: 126 },
  ],
};

const cola = {
  fdcId: 2678649,
  description: "COCA-COLA, COLA",
  dataType: "Branded",
  brandName: "COCA-COLA",
  brandOwner: "Coca-Cola USA Operations",
  servingSize: 355,
  servingSizeUnit: "MLT",
  householdServingFullText: "1 CAN",
  foodNutrients: [kcal],
  foodMeasures: [],
};

test("maps a survey food", async () => {
  assert.deepEqual(await searchUsda("banana raw", "generic", "k", respondWith([banana])), [
    {
      id: "usda:2709224",
      tier: "government",
      name: "Banana, raw",
      brand: null,
      url: "https://fdc.nal.usda.gov/food-details/2709224/nutrients",
      basis: "100g",
      macros: {
        kcal: 97,
        protein: 0.74,
        fat: 0.28,
        carbs: 22.71,
        fiber: 1.7,
        sugar: 15.8,
        sodium: 0,
        potassium: 326,
      },
      servingGrams: null,
      portions: [
        { label: "1 cup, mashed", grams: 225 },
        { label: "1 banana", grams: 126 },
      ],
    },
  ]);
});

test("reads a branded drink per 100 ml and leaves missing nutrients out", async () => {
  const [c] = await searchUsda("cola", "packaged", "k", respondWith([cola]));
  assert.equal(c.basis, "100ml");
  assert.equal(c.brand, "COCA-COLA");
  assert.equal(c.servingGrams, 355);
  assert.deepEqual(c.portions, [{ label: "1 CAN", grams: 355 }]);
  assert.deepEqual(c.macros, { kcal: 39 });
});

test("trusts only weight and volume serving units", async () => {
  const units = ["g", "GRM", "ml", "MLT", "MG", "IU", undefined];
  const foods = units.map((servingSizeUnit) => ({ ...cola, servingSizeUnit }));
  const found = await searchUsda("cola", "packaged", "k", respondWith(foods));
  assert.deepEqual(found.map((c) => c.basis), ["100g", "100g", "100ml", "100ml", "100g", "100g", "100g"]);
  assert.deepEqual(found.map((c) => c.servingGrams), [355, 355, 355, 355, null, null, null]);
  assert.deepEqual(found.map((c) => c.portions.length), [1, 1, 1, 1, 0, 0, 0]);
});

test("falls back to the brand owner", async () => {
  const foods = [
    { ...cola, brandName: undefined },
    { ...cola, brandName: undefined, brandOwner: undefined },
  ];
  const found = await searchUsda("cola", "packaged", "k", respondWith(foods));
  assert.deepEqual(found.map((c) => c.brand), ["Coca-Cola USA Operations", null]);
});

test("prefers calorie ids in order, keeps zero and skips foods without calories", async () => {
  const nutrients = [
    [{ nutrientId: 2048, value: 3 }, { nutrientId: 2047, value: 2 }, { nutrientId: 1008, value: 1 }],
    [{ nutrientId: 2048, value: 3 }, { nutrientId: 2047, value: 2 }],
    [{ nutrientId: 2048, value: 3 }],
    [{ nutrientId: 1008, value: 0 }],
    [{ nutrientId: 1003, value: 5 }],
  ];
  const foods = nutrients.map((foodNutrients) => ({ ...banana, foodNutrients }));
  const found = await searchUsda("banana", "generic", "k", respondWith(foods));
  assert.deepEqual(found.map((c) => c.macros.kcal), [1, 2, 3, 0]);
});

test("puts the named brand first and keeps 12 rows", async () => {
  const store = Array.from({ length: 44 }, (_, i) => ({ ...cola, fdcId: 100 + i, brandName: "Store" }));
  const foods = [...store, { ...cola, fdcId: 1, brandName: "ACME'S" }, { ...cola, fdcId: 2, brandName: undefined, brandOwner: "Acme's Foods Inc" }];
  const ids = async (brand: string | null) => (await searchUsda("cola", "packaged", "k", respondWith(foods), brand)).map((c) => c.id);
  const named = await ids("Acmes");
  assert.deepEqual([named.length, ...named.slice(0, 3)], [12, "usda:1", "usda:2", "usda:100"]);
  assert.equal((await ids("Ácmes"))[0], "usda:1");
  for (const brand of [null, "Other", "!"]) assert.deepEqual((await ids(brand)).slice(0, 2), ["usda:100", "usda:101"]);
});

test("sends the key in a header and picks data types by kind", async () => {
  for (const kind of ["packaged", "generic", "dish", "restaurant"] as const) {
    let calls = 0;
    await searchUsda("oats", kind, "secret", async (url, init) => {
      calls++;
      assert.equal(url, "https://api.nal.usda.gov/fdc/v1/foods/search");
      assert.equal(init?.method, "POST");
      assert.equal(new Headers(init?.headers).get("X-Api-Key"), "secret");
      assert.ok(init?.signal);
      assert.deepEqual(JSON.parse(String(init?.body)), {
        query: "oats",
        dataType: kind === "packaged" ? ["Branded"] : ["Foundation", "SR Legacy", "Survey (FNDDS)"],
        pageSize: kind === "packaged" ? 50 : 12,
      });
      return Response.json({ foods: [] });
    });
    assert.equal(calls, 1);
  }
});

const sentQuery = async (query: string) => {
  let sent: string | null = null;
  await searchUsda(query, "generic", "k", async (_url, init) => {
    sent = JSON.parse(String(init?.body)).query;
    return Response.json({ foods: [] });
  });
  return sent;
};

test("turns symbols USDA rejects or reads as operators into spaces", async () => {
  const cases = [
    ["ground beef 80/20 cooked", "ground beef 80 20 cooked"],
    ["half/half", "half half"],
    ["egg: boiled!", "egg boiled"],
    ["egg [boiled", "egg boiled"],
    ["rice (white, cooked)", "rice white cooked"],
    ["+milk -skim \"whole milk\" 'raw'", "milk skim whole milk raw"],
    ["mac & cheese - baked", "mac cheese baked"],
    ["st. louis ribs 2.", "st louis ribs 2"],
    ["chicken NOT fried", "chicken not fried"],
    ["egg\\boiled\n*large*", "egg boiled large"],
  ];
  for (const [query, sent] of cases) assert.equal(await sentQuery(query), sent);
});

test("keeps the symbols that are part of a food name", async () => {
  const kept = ["2% milk", "2 % milk", "2.5% milk", "m&m's", "7-up", "味噌汁", "दही", "ガパオ", "김치"];
  for (const query of kept) assert.equal(await sentQuery(query), query);
  assert.equal(await sentQuery("reese’s"), "reese's");
});

test("strips accents from Latin letters, which USDA cannot match", async () => {
  const cases = [
    ["crème brûlée", "creme brulee"],
    ["cre\u0300me", "creme"],
    ["Jalapeño", "jalapeno"],
    ["phở bò", "pho bo"],
  ];
  for (const [query, sent] of cases) assert.equal(await sentQuery(query), sent);
});

test("sends no request when only symbols are left", async () => {
  for (const query of ["", "  ", "?!/", "%", "- & ' ."]) assert.equal(await sentQuery(query), null);
});

test("returns nothing and logs one line without the food when a search fails", async (t) => {
  const log = t.mock.method(console, "error", () => {});
  const failures: (typeof fetch)[] = [
    async () => new Response("oats", { status: 429 }),
    async () => new Response("<html>oats"),
    async () => {
      throw new DOMException("oats", "TimeoutError");
    },
  ];
  for (const [i, fetchFn] of failures.entries()) {
    assert.deepEqual(await searchUsda("oats", "generic", "secret", fetchFn), []);
    assert.equal(log.mock.callCount(), i + 1);
    assert.doesNotMatch(String(log.mock.calls[i].arguments), /oats|secret/);
  }
});
