import assert from "node:assert/strict";
import { test } from "node:test";
import { askGemini, type Photo } from "./gemini.ts";
import { mentionsWeight, parseFoods, resolveFood, resolveFoods, type Source } from "./resolve.ts";
import { USDA_ICON } from "./usda-icon.ts";

const macros = { kcal: 100, protein: 1, fat: 1, carbs: 22, fiber: 3, sugar: 14, sodium: 1, potassium: 400 };
const banana = { name: "Banana", brand: null, kind: "generic", query: "banana raw", amount: null, count: 1, grams: 110, macros, confidence: 0.85 };
const burger = {
  ...banana, name: "Burger Hut Big Stack", brand: "Burger Hut", kind: "restaurant", count: 2, grams: 400,
  macros: { ...macros, kcal: 1150, protein: 50, fat: 60, carbs: 100 }, brandDomain: "burgerhut.com",
};
const usdaRow = {
  fdcId: 7, description: "Bananas, raw", dataType: "SR Legacy",
  foodNutrients: [[1008, 89], [1003, 1.1], [1004, 0.3], [1005, 22.8]].map(([nutrientId, value]) => ({ nutrientId, value })),
};
const richRow = { ...usdaRow, foodNutrients: [{ nutrientId: 1008, value: 300 }] };
const pick = (id: string | null, grams = 118) => ({ picks: [{ item: 0, ids: id ? [id] : [], grams }] });
const burgerSite = {
  "https://www.burgerhut.com/sitemap.xml": "<loc>https://www.burgerhut.com/menu/big-stack</loc>",
  "https://www.burgerhut.com/menu/big-stack": "<p>Big Stack has 550 calories</p>",
};

async function run(
  foods: unknown,
  { picks, mealName, rows = [usdaRow], hits = [], pages = {}, icons = {}, usdaKey = "key", entry = "entry", fatSecret }: {
    picks?: unknown; mealName?: unknown; rows?: unknown[]; hits?: unknown[]; usdaKey?: string; entry?: string | Photo; fatSecret?: unknown[];
    pages?: Record<string, string>; icons?: Record<string, string>;
  } = {},
) {
  const events: Source[][] = [];
  const prompts: string[] = [];
  const asks: { user: string; photo?: Photo }[] = [];
  const searches: string[] = [];
  const cached = new Map(Object.entries(icons).map(([host, icon]) => [`icon:${host}`, icon]));
  const answers = [{ foods, mealName }, picks];
  const result = await resolveFood(entry, {
    ask: async (_system, user, _timeoutMs, photo) => {
      asks.push({ user, photo });
      prompts.push(user);
      const json = answers.shift();
      if (!json) throw new Error("no answer");
      return { json, tokens: 10 };
    },
    cache: {
      get: async (key) => cached.has(key) ? { value: cached.get(key)!, fetchedAt: Date.now() } : null,
      set: async () => {},
    },
    usdaKey,
    fatSecret: fatSecret && (async () => (searches.push("fatsecret"), { foods_search: { results: { food: fatSecret } } })),
    onSources: (sources) => void events.push(sources),
    fetchFn: async (url) => {
      searches.push(new URL(String(url)).host);
      return Response.json(String(url).includes("usda") ? { foods: rows } : { hits });
    },
    fetchPage: async (url) =>
      pages[url] === undefined ? null : { url, contentType: "text/html", body: new TextEncoder().encode(pages[url]) },
  });
  return { ...result, events, prompts, searches, asks };
}

test("uses a picked USDA row and fills its gaps from the estimate", async () => {
  const { items, totals, events, tokens } = await run([banana], {
    picks: pick("usda:7"),
  });
  const [item] = items;
  assert.equal(item.source, "USDA");
  assert.equal(item.qty, 118);
  assert.equal(item.confidence, 0.9);
  assert.deepEqual(item.macros, { kcal: 105, protein: 1.3, fat: 0.4, carbs: 26.9, fiber: 3.2, sugar: 15, sodium: 1, potassium: 429 });
  assert.equal(item.reasoning.dataSource, "[USDA FoodData Central](https://fdc.nal.usda.gov/food-details/7/nutrients)");
  assert.deepEqual(totals, item.macros);
  assert.deepEqual(events, [[{ host: "fdc.nal.usda.gov", icon: USDA_ICON }]]);
  assert.equal(tokens, 20);
});

test("what a source lacks is estimated for the matched amount", async () => {
  const resolve = async (nutrients: number[][], food = banana) => {
    const rows = [{ ...usdaRow, foodNutrients: nutrients.map(([nutrientId, value]) => ({ nutrientId, value })) }];
    return (await run([food], { picks: pick("usda:7", 165), rows })).items[0].macros;
  };
  const full = await resolve([[1008, 89], [1003, 1.1], [1004, 0.3], [1005, 22.8]]);
  assert.deepEqual([full.kcal, full.fiber, full.potassium], [147, 4.5, 600]);
  const partial = await resolve([[1008, 80], [1003, 1]]);
  assert.deepEqual([partial.kcal, partial.protein, partial.carbs, partial.potassium], [132, 1.6, 29, 528]);
  const diet = await resolve([[1008, 5]], { ...banana, macros: { ...macros, kcal: 1, sodium: 40 } });
  assert.deepEqual([diet.kcal, diet.sodium], [8, 60]);
  const typed = (await run([{ ...banana, stated: { kcal: 200 } }], { picks: pick("usda:7", 165), entry: "banana 200 calories" })).items[0].macros;
  assert.deepEqual([typed.kcal, typed.potassium], [200, 800]);
});

test("a wrong weight guess does not change what a per-item page lacks", async () => {
  const resolve = async (guess: object, panel: string) => {
    const pages = { ...burgerSite, "https://www.burgerhut.com/menu/big-stack": `<p>${panel}</p>` };
    return (await run([{ ...burger, count: 1, ...guess }], { pages })).items[0];
  };
  const estimate = { ...burger.macros, kcal: 500, sodium: 1000 };
  const table = (grams: number, kcal: number) =>
    `Per portion (${grams}g) Per 100g Energy ${kcal}kcal 1kcal Protein 26g 1g Fat 28g 1g Carbohydrate 44g 1g`;
  const light = await resolve({ grams: 150, macros: estimate }, table(300, 550));
  assert.deepEqual([light.qty, light.macros.kcal, light.macros.sodium], [300, 550, 1100]);
  const heavy = await resolve({ grams: 300, macros: estimate }, table(210, 510));
  assert.deepEqual([heavy.qty, heavy.macros.sodium], [210, 1020]);
  const drink = await resolve({ grams: 300, macros: { ...macros, kcal: 2, sodium: 40 } }, "Per portion (500g) Per 100g Energy 5kcal 1kcal");
  assert.deepEqual([drink.source, drink.qty, drink.macros.kcal, drink.macros.sodium], ["brand", 500, 5, 40]);
});

test("a typed weight or volume beats the picked grams", async () => {
  const written = ["110g", "110 grams", "0.11 kg", "3.9 oz", "3,9 ounces", "1/4 lb", "½ pound", "110ml", "110 mL", "0.11 l", "3.7 fl oz", "3.7 fl. oz", "x2 55g", "2 x 55g", "2x55 g",
    "about 110g", "around 110 g", "approx. 110g", "~110g", "3.9-oz", "11 cl", "1.1 dl", "⅓ lb", "⅔ lb", "110g cooked", "4 oz raw", "110 g dry", "110g uncooked", "55g x2", "~55g cooked x 2"];
  for (const amount of written) {
    for (const grams of [75, 118, 170]) {
      const { items } = await run([{ ...banana, amount }], { picks: pick("usda:7", grams) });
      assert.equal(items[0].qty, 110, `${amount} picked as ${grams}`);
      assert.equal(items[0].macros.kcal, 98, amount);
    }
  }
  for (const amount of ["30g protein", "1 cup", "2 large", "1 glass", "x2", "2 lbs burger", "1-2 oz", "about 2", "110g cooked rice", "g"]) {
    assert.equal((await run([{ ...banana, amount }], { picks: pick("usda:7") })).items[0].qty, 118, amount);
  }
});

test("salmon 180g stays 180 g", async () => {
  const salmon = { ...banana, name: "Grilled salmon", amount: "180g", grams: 180, macros: { ...macros, kcal: 371 } };
  const rows = [{ ...usdaRow, foodNutrients: [{ nutrientId: 1008, value: 206 }] }];
  for (const grams of [85, 280]) {
    const { items } = await run([salmon], { picks: pick("usda:7", grams), rows });
    assert.deepEqual([items[0].source, items[0].qty, items[0].macros.kcal], ["USDA", 180, 371]);
  }
});

test("picked grams far from the split's are not used", async () => {
  const eggs = { ...banana, name: "Eggs", amount: "2", count: 2, grams: 100 };
  for (const [picked, qty] of [[50, 100], [59, 100], [60, 60], [92, 92], [160, 160], [161, 100], [0, 100], [900, 100]]) {
    assert.equal((await run([eggs], { picks: pick("usda:7", picked) })).items[0].qty, qty, `picked ${picked}`);
  }
});

test("a typed weight takes its share of an item with a known weight", async () => {
  const pages = {
    ...burgerSite,
    "https://www.burgerhut.com/menu/big-stack": "<p>Per portion (200g) Per 100g Energy 400kcal 200kcal Fat 20g 10g</p>",
  };
  const part = { ...burger, amount: "130g", count: 1, grams: 130, macros: { ...macros, kcal: 270 } };
  const [item] = (await run([part], { pages, entry: "Big Stack 130g" })).items;
  assert.deepEqual([item.source, item.qty, item.macros.kcal, item.macros.fat], ["brand", 130, 260, 13]);
  assert.equal(item.macros.protein, macros.protein);
  assert.match(item.reasoning.confidenceAnalysis, /estimated the protein and carbs\. The amount you wrote was counted as 130 g\./);

  const two = { ...part, amount: "2 x 130g", count: 2, grams: 260, macros: { ...macros, kcal: 540 } };
  assert.equal((await run([two], { pages })).items[0].macros.kcal, 520);
  const [counted] = (await run([{ ...part, amount: "x1" }], { pages })).items;
  assert.deepEqual([counted.qty, counted.macros.kcal], [200, 400]);
  assert.match(counted.reasoning.confidenceAnalysis, /Counted as 1 item\./);
  const photo = { base64: "AAAA", mimeType: "image/jpeg" };
  const [seen] = (await run([{ ...part, amount: null }], { pages, entry: photo })).items;
  assert.deepEqual([seen.qty, seen.macros.kcal], [200, 400]);
});

test("label rounding on a small weighed item is judged per item", async () => {
  const pages = {
    ...burgerSite,
    "https://www.burgerhut.com/menu/big-stack": "<p>Per portion (20g) Per 100g Energy 40kcal 200kcal Protein 1g 5g Fat 2g 10g Carbohydrate 7.5g 37.5g</p>",
  };
  for (const [grams, kcal] of [[20, 40], [30, 60]]) {
    const food = { ...burger, amount: `${grams}g`, count: 1, grams, macros: { ...macros, kcal } };
    const [item] = (await run([food], { pages })).items;
    assert.deepEqual([item.source, item.qty, item.macros.kcal], ["brand", grams, kcal]);
  }
});

test("an official page wins without a second AI call", async () => {
  const { items, prompts, events } = await run([burger], { pages: burgerSite });
  assert.equal(items[0].source, "brand");
  assert.equal(items[0].macros.kcal, 1100);
  assert.equal(items[0].reasoning.dataSource, "[burgerhut.com](https://www.burgerhut.com/menu/big-stack)");
  assert.equal(prompts.length, 1);
  assert.equal(events[0][0].host, "www.burgerhut.com");
});

test("says so when a branded food gets an unbranded row", async () => {
  const food = { ...burger, count: 1, grams: 110, macros, portionNotes: "Assumed one burger." };
  const general = "Uses a general match, not numbers from Burger Hut.";
  const { items } = await run([food], { picks: pick("usda:7") });
  assert.equal(items[0].confidence, 0.8);
  assert.match(items[0].reasoning.confidenceExplanation, /general match/i);
  assert.equal(items[0].reasoning.portionNotes, `Counted as 118 g in total. ${general}`);
  const sameAmount = await run([food], { picks: pick("usda:7", 110) });
  assert.equal(sameAmount.items[0].reasoning.portionNotes, `Assumed one burger. ${general}`);
  const noNotes = await run([{ ...food, portionNotes: undefined }], { picks: pick("usda:7", 110) });
  assert.equal(noNotes.items[0].reasoning.portionNotes, general);
  const named = await run([food], { picks: pick("usda:7"), rows: [{ ...usdaRow, description: "BURGER HUT, banana" }] });
  assert.doesNotMatch(named.items[0].reasoning.confidenceExplanation, /general match/i);
  assert.equal(named.items[0].reasoning.portionNotes, "Counted as 118 g in total.");
});

test("drops filler assumptions and keeps specific ones", async () => {
  const kept = ["Standard handful portion of 30g", "Cooked in butter, standard portion", "Standard recipe with butter and cream"];
  const filler = ["Standard restaurant preparation", "No modifications made to ingredients", "Standard size slice", "Standard Chipotle portion sizes used", "Standard restaurant serving size and portioning used", "Standard restaurant portion sizes applied"];
  const { items } = await run([{ ...banana, assumptions: [...filler, ...kept] }]);
  assert.deepEqual(items[0].reasoning.assumptions, kept);
});

test("a packaged food can come from Open Food Facts", async () => {
  const hit = { code: "123", product_name: "Bar", nutriments: { "energy-kcal_100g": 90 } };
  const { items, searches } = await run([{ ...banana, kind: "packaged" }], { picks: pick("off:123", 100), rows: [], hits: [hit] });
  assert.equal(items[0].source, "OFF");
  assert.equal(items[0].confidence, 0.85);
  assert.deepEqual(searches, ["api.nal.usda.gov", "search.openfoodfacts.org"]);
});

test("keeps the estimate and names no source when nothing fits", async () => {
  const cases = {
    "no match": { picks: pick(null) },
    "unknown id": { picks: pick("usda:999") },
    "far from the estimate": { picks: pick("usda:7"), rows: [richRow] },
    "pick failed": {},
    "nothing found": { rows: [] },
    "no USDA key": { usdaKey: "", picks: pick("usda:7") },
  };
  for (const [name, options] of Object.entries(cases)) {
    const { items, events } = await run([banana], options);
    assert.equal(items[0].source, "ai-estimate", name);
    assert.deepEqual(items[0].macros, macros, name);
    assert.equal(items[0].confidence, 0.85, name);
    assert.equal(items[0].reasoning.dataSource, "AI estimate based on typical USDA values", name);
    assert.deepEqual(events, [], name);
  }
});

test("water and non-food are not looked up", async () => {
  const { items, totals, searches } = await run([
    { name: "Water", kind: "water", macros: { water: 500 }, confidence: 0.95 },
    { name: "hello", kind: "none", macros, confidence: 0.4 },
  ]);
  assert.equal(items[0].macros.water, 500);
  assert.equal(items[1].macros.kcal, 0);
  assert.equal(items[1].confidence, 0);
  assert.equal(items[1].qty, 0);
  assert.equal(totals.water, 500);
  assert.deepEqual(searches, []);
});

test("looks up at most 6 foods and adds up all of them", async () => {
  const { searches, totals } = await run(Array(8).fill(banana), { rows: [] });
  assert.equal(searches.length, 6);
  assert.equal(totals.kcal, 800);
});

test("a late icon is sent as null and links from the AI are removed", async () => {
  const food = { ...banana, interpretation: "See https://evil.example/x now" };
  const { items } = await run([food], { picks: pick("usda:7") });
  const { events } = await run([burger], { pages: burgerSite });
  assert.equal(events[0][0].icon, null);
  assert.equal(items[0].reasoning.interpretation, "See now");
});

test("rejects a split without foods or with impossible numbers", async () => {
  await assert.rejects(run([]), /no foods/);
  await assert.rejects(run([{ ...banana, macros: { ...macros, kcal: 1e308 } }]), /malformed/);
});

test("askGemini retries broken JSON and rate limits on the backup model", async () => {
  const good = Response.json({ candidates: [{ content: { parts: [{ text: '{"a":1}' }] } }], usageMetadata: { totalTokenCount: 5 } });
  const broken = Response.json({ candidates: [{ content: { parts: [{ text: '{"a":' }] } }], usageMetadata: { totalTokenCount: 5 } });
  for (const [first, tokens, waits] of [[broken, 10, []], [new Response("", { status: 429 }), 5, [60]]] as const) {
    const replies = [first, good.clone()];
    const urls: string[] = [];
    const limits: number[] = [];
    const config = {
      apiKey: "k",
      models: { primary: "main", fallback: "backup" },
      isRateLimited: async () => false,
      setRateLimited: async (seconds: number) => void limits.push(seconds),
    };
    const ask = askGemini(config, "s", "u", 1000, undefined, async (url) => (urls.push(String(url)), replies.shift()!));
    assert.deepEqual(await ask, { json: { a: 1 }, tokens });
    assert.deepEqual(urls.map((url) => url.match(/models\/(\w+)/)![1]), ["main", "backup"]);
    assert.deepEqual(limits, waits);
  }
});

test("a photo is sent to the AI, keeps its visible portion and never sounds certain", async () => {
  const photo = { base64: "AAAA", mimeType: "image/jpeg" };
  const { items, asks } = await run([{ ...banana, confidence: 0.95 }], { picks: pick("usda:7", 150), entry: photo });
  assert.equal(asks[0].photo, photo);
  assert.equal(asks[1].photo, undefined);
  assert.match(asks[1].user, /"amount":"110g"/);
  assert.equal(items[0].qty, 110);
  assert.equal(items[0].source, "USDA");
  assert.equal(items[0].confidence, 0.8);
  assert.match(items[0].reasoning.confidenceExplanation, /photo/);
});

test("explains what each score rests on and how it was set", async () => {
  const why = async (food: unknown, options: Parameters<typeof run>[1] = {}) => (await run([food], options)).items[0].reasoning.confidenceAnalysis;
  const matched = 'The numbers were matched to “Bananas, raw” in USDA FoodData Central.';
  assert.equal(await why(banana, { picks: pick("usda:7") }),
    `${matched} You gave no amount, so 118 g was assumed.\n\nA match like this scores at least 90%, even when the amount is assumed. Next time, add the weight.`);
  assert.equal(await why({ ...banana, amount: "110g", confidence: 0.95 }, { picks: pick("usda:7", 110), entry: "Banana 110G" }),
    `${matched} The amount you wrote was counted as 110 g.\n\nThe AI rated this 95%.`);
  assert.match(await why({ ...banana, amount: "x1" }, { picks: pick("usda:7") }), /USDA FoodData Central\. Counted as 118 g\./);
  assert.equal(await why(burger, { pages: burgerSite }),
    "The numbers come from the official page on burgerhut.com. The AI estimated the protein, fat and carbs. Counted as 2 items.\n\nA match like this scores at least 90%.");
  assert.equal(await why({ ...burger, count: 1, grams: 110, macros, confidence: 0.9 }, { picks: pick("usda:7", 110) }),
    "These are not numbers from Burger Hut. They were matched to “Bananas, raw” in USDA FoodData Central. Counted as 1 item, 110 g.\n\nThe AI rated this 90%. Without the brand's own numbers, the score stops at 80%. Picking the item in food search scores 95%.");
  const hit = { code: "123", product_name: "Bar", nutriments: { "energy-kcal_100g": 90 } };
  assert.match(await why({ ...banana, kind: "packaged" }, { picks: pick("off:123", 100), rows: [], hits: [hit] }),
    /which anyone can edit\..*\n\nMatches in Open Food Facts always score 85%\. Scanning the barcode scores 95%\.$/);
  assert.equal(await why({ ...banana, kind: "dish", confidence: 0.65 }, { picks: pick(null) }),
    "No database match was used, so the AI estimated these numbers. You gave no amount, so 110 g was assumed.\n\nThe AI rated its own estimate 65%. Next time, add the weight and main ingredients.");
  assert.match(await why({ ...banana, confidence: undefined }, { picks: pick(null) }), /The AI gave no rating, so this started at 60%\./);
  assert.equal(await why({ ...banana, confidence: 0.95 }, { picks: pick("usda:7", 110), entry: { base64: "AAAA", mimeType: "image/jpeg" } }),
    `${matched} The portion was judged from the photo, about 110 g.\n\nThe AI rated this 95%. Photos never score above 80%. Typing the food with its weight can score higher.`);
  assert.equal(await why({ name: "Water", kind: "water", macros: { water: 250 }, confidence: 0.95 }),
    "Plain water has no calories. You gave no amount, so 250 ml was assumed.\n\nThe AI rated its own estimate 95%.");
  assert.match(await why({ name: "hello", kind: "none", macros }), /^This was not recognized as a food/);
});

test("a photo without food has no items", async () => {
  const { items } = await run([{ ...banana, kind: "none" }], { entry: { base64: "AAAA", mimeType: "image/jpeg" } });
  assert.deepEqual(items, []);
});

test("passes on a meal name without links, and leaves out a missing one", async () => {
  assert.equal((await run([banana], { mealName: "Banana [bowl](https://evil.example)" })).mealName?.includes("http"), false);
  assert.equal((await run([banana], { mealName: "Banana bowl" })).mealName, "Banana bowl");
  for (const mealName of [null, undefined, "", 5]) assert.equal("mealName" in await run([banana], { mealName }), false);
});

test("reports at most four sites", async () => {
  const names = ["One", "Two", "Three", "Four", "Five"];
  const foods = names.map((name) => ({ ...burger, name: `${name} Big Stack`, brand: name, brandDomain: `${name.toLowerCase()}.com` }));
  const pages = Object.fromEntries(foods.flatMap(({ brandDomain }) => {
    const page = `https://www.${brandDomain}/menu/big-stack`;
    return [[`https://www.${brandDomain}/sitemap.xml`, `<loc>${page}</loc>`], [page, "<p>Big Stack has 550 calories</p>"]];
  }));
  const { items, events } = await run(foods, { pages });
  assert.deepEqual(items.map(({ source }) => source), Array(5).fill("brand"));
  assert.equal(events[0].length, 4);
});

const steakBowl = {
  food_id: "77", food_name: "Steak Bowl", brand_name: "Burger Hut Grill",
  servings: { serving: { serving_id: "1", serving_description: "1 bowl", calories: "600", protein: "33", fat: "27", carbohydrate: "57" } },
};

test("a restaurant without item pages falls back to FatSecret", async () => {
  const { items, events, searches } = await run([burger], { picks: pick("fs:77", 1), fatSecret: [steakBowl] });
  assert.equal(items[0].source, "FatSecret");
  assert.equal(items[0].macros.kcal, 1200);
  assert.equal(items[0].qty, 400);
  assert.equal(items[0].confidence, 0.85);
  assert.match(items[0].reasoning.dataSource, /^\[FatSecret\]\(https:\/\/foods\.fatsecret\.com\//);
  assert.match(items[0].reasoning.confidenceAnalysis, /“Steak Bowl” in FatSecret\. Counted as 2 items\.\n\nMatches in FatSecret always score 85%/);
  assert.equal(events[0][0].host, "foods.fatsecret.com");
  assert.ok(searches.includes("fatsecret"));
});

test("FatSecret is not asked when the restaurant's page has every macro, or for a plain food", async () => {
  const page = "<p>Big Stack 550 calories Protein 26 g Fat 30 g Carbs 44 g</p>";
  const whole = { ...burgerSite, "https://www.burgerhut.com/menu/big-stack": page };
  assert.ok(!(await run([burger], { pages: whole, fatSecret: [steakBowl] })).searches.includes("fatsecret"));
});

const stackRow = {
  food_id: "78", food_name: "Big Stack", brand_name: "Burger Hut", food_url: "https://foods.fatsecret.com/big-(stack)",
  servings: { serving: { serving_id: "1", serving_description: "1 burger", calories: "500", protein: "25", fat: "28", carbohydrate: "40", sodium: "900" } },
};

test("FatSecret fills what the page leaves out, without another AI call", async () => {
  const { items: [item], events, prompts } = await run([burger], { pages: burgerSite, fatSecret: [steakBowl, stackRow] });
  assert.deepEqual([item.source, item.confidence, prompts.length], ["brand", 0.9, 1]);
  assert.deepEqual(item.macros, { kcal: 1100, protein: 55, fat: 61.6, carbs: 88, fiber: 2.9, sugar: 13.4, sodium: 1980, potassium: 383 });
  assert.equal(item.reasoning.dataSource,
    "[burgerhut.com](https://www.burgerhut.com/menu/big-stack) [FatSecret](https://foods.fatsecret.com/big-%28stack%29)");
  assert.deepEqual(events[0].map(({ host }) => host), ["www.burgerhut.com", "foods.fatsecret.com"]);
  assert.match(item.reasoning.confidenceAnalysis,
    /^The numbers come from the official page on burgerhut\.com\. The protein, fat, carbs and sodium came from “Big Stack” in FatSecret\. The AI estimated the fiber, sugar and potassium\. Counted/);

  const typed = (await run([{ ...burger, stated: { kcal: 1000, fat: 50 } }], { pages: { ...burgerSite,
    "https://www.burgerhut.com/menu/big-stack": "<p>Big Stack has 550 calories and 26 g of protein</p>" }, fatSecret: [stackRow], entry: "2 big stacks 1000 calories 50g fat" })).items[0];
  assert.deepEqual([typed.macros.kcal, typed.macros.protein, typed.macros.fat, typed.macros.carbs, typed.macros.sodium], [1000, 47.3, 50, 80, 1800]);
  assert.match(typed.reasoning.confidenceAnalysis, /The carbs and sodium came from .* You gave the calories and fat\./);
});

test("FatSecret never pushes out another food's source", async () => {
  const names = ["one", "two", "three", "four"];
  const foods = names.map((name) => ({ ...burger, name: "Big Stack", brand: name, brandDomain: `${name}.com` }));
  const pages = Object.fromEntries(names.flatMap((name) => {
    const page = `https://www.${name}.com/menu/big-stack`;
    return [[`https://www.${name}.com/sitemap.xml`, `<loc>${page}</loc>`], [page, "<p>Big Stack has 550 calories</p>"]];
  }));
  const { items, events } = await run(foods, { pages, fatSecret: [{ ...stackRow, brand_name: "One" }] });
  assert.match(items[0].reasoning.dataSource, /FatSecret/);
  assert.deepEqual(events[0].map(({ host }) => host).sort(), names.map((name) => `www.${name}.com`).sort());
});

test("a failed, useless or late FatSecret answer keeps the page match and does not hold up the pick", async (t) => {
  t.mock.method(console, "error", () => {});
  const plain = await run([burger], { pages: burgerSite });
  for (const fatSecret of [[], [steakBowl], [null]]) {
    const { items, events } = await run([burger], { pages: burgerSite, fatSecret });
    assert.deepEqual([items, events], [plain.items, plain.events]);
  }
  for (const [answerMs, sources] of [[60, 2], [600, 1]]) {
    const order: string[] = [];
    const { items } = await resolveFoods(parseFoods([burger, banana], ""), "", {
      ask: async () => (order.push("pick"), { json: pick("usda:7"), tokens: 1 }),
      cache: { get: async () => null, set: async () => {} },
      usdaKey: "key",
      fatSecret: async (query) => query === "banana raw" ? {} : new Promise((resolve) => setTimeout(() => (order.push("fatsecret"), resolve({ foods_search: { results: { food: stackRow } } })), answerMs)),
      onSources: () => {},
      fetchFn: async () => Response.json({ foods: [usdaRow] }),
      fetchPage: async (url) => {
        const text = (burgerSite as Record<string, string>)[url];
        return text === undefined ? null : { url, contentType: "text/html", body: new TextEncoder().encode(text) };
      },
    }, Date.now() + 300);
    assert.deepEqual([order[0], items[1].source], ["pick", "USDA"]);
    assert.deepEqual([items[0].macros.kcal, items[0].reasoning.dataSource.split(" ").length], [1100, sources]);
  }
});

test("a close match is used for a plain dish, says so and is capped", async () => {
  const close = (grams: number) => ({ picks: [{ item: 0, ids: ["usda:7"], match: "close", grams }] });
  const dish = { ...banana, kind: "dish", confidence: 0.95 };
  const { items } = await run([dish], { picks: close(118) });
  assert.equal(items[0].source, "USDA");
  assert.equal(items[0].confidence, 0.8);
  assert.equal(items[0].reasoning.confidenceExplanation, "Closest match in USDA FoodData Central");
  assert.match(items[0].reasoning.confidenceAnalysis, /come from the closest match, “Bananas, raw”.*A close match never scores above 80%/s);
  assert.equal((await run([dish], { picks: close(160) })).items[0].source, "ai-estimate");
  assert.equal((await run([{ ...burger, count: 1, grams: 118, macros }], { picks: close(118) })).items[0].source, "ai-estimate");
});

const ranked = (ids: unknown, match = "same", grams = 118) => ({ picks: [{ item: 0, ids, match, grams }] });
const barHit = { code: "123", product_name: "Secret bar", nutriments: { "energy-kcal_100g": 90 } };
const bar = { ...banana, name: "Bar", kind: "packaged" };

test("the next best match is tried when the first fails the checks", async () => {
  const best = async (ids: unknown, rows = [richRow]) => (await run([bar], { picks: ranked(ids), rows, hits: [barHit] })).items[0];
  const second = await best(["usda:7", "off:123"]);
  assert.deepEqual([second.source, second.macros.kcal, second.confidence], ["OFF", 99, 0.85]);
  assert.match(second.reasoning.dataSource, /^\[Open Food Facts\]\([^ ]+\)$/);
  const known = await best(["usda:999", null, "off:123"]);
  assert.deepEqual([known.source, known.macros.kcal], ["OFF", 99]);
  assert.equal((await best(["usda:7", "usda:7", "off:123"])).source, "OFF");
  assert.equal((await best(["usda:1", "usda:2", "usda:3", "off:123"])).source, "ai-estimate");
  for (const ids of [[], null, undefined, "off:123", {}]) assert.equal((await best(ids)).source, "ai-estimate");

  const first = await best(["usda:7", "off:123"], [usdaRow]);
  assert.deepEqual([first.source, first.macros.kcal], ["USDA", 105]);
  assert.equal((await best(["off:123", "usda:7"], [usdaRow])).source, "OFF");
});

test("each match in the list gets its own portion", async () => {
  const serving = { serving_id: "1", serving_description: "1 bar", calories: "100", protein: "1", fat: "1", carbohydrate: "22" };
  const fatSecret = [{ food_id: "77", food_name: "Bar", servings: { serving } }];
  const [item] = (await run([bar], { picks: ranked(["usda:7", "fs:77"], "same", 150), rows: [richRow], fatSecret })).items;
  assert.deepEqual([item.source, item.qty, item.macros.kcal], ["FatSecret", 110, 100]);
});

test("picked grams for a rejected first match are not used for the next one", async () => {
  const branded = (servingSize: number, servingSizeUnit: string, kcal: number) =>
    ({ ...usdaRow, dataType: "Branded", servingSize, servingSizeUnit, foodNutrients: [{ nutrientId: 1008, value: kcal }] });
  const weighed = (grams: number) => [{ food_id: "77", food_name: "Bar", servings: { serving: {
    serving_id: "1", serving_description: "1 serving", metric_serving_amount: String(grams), metric_serving_unit: "g", calories: "220", protein: "20", fat: "8", carbohydrate: "17",
  } } }];
  for (const [grams, row, picked] of [[60, branded(90, "g", 20), 90], [100, branded(142, "ml", 15), 142]] as const) {
    const food = { ...bar, amount: "1 serving", grams, macros: { ...macros, kcal: 220 } };
    const [item] = (await run([food], { picks: ranked(["usda:7", "fs:77"], "same", picked), rows: [row], fatSecret: weighed(grams) })).items;
    assert.deepEqual([item.source, item.qty, item.macros.kcal], ["FatSecret", grams, 220]);
  }
});

test("a close match has no second choice, and a brand still never uses one", async () => {
  const source = async (food: unknown, ids: string[], rows: unknown[]) =>
    (await run([food], { picks: ranked(ids, "close"), rows, hits: [barHit] })).items[0].source;
  assert.equal(await source(bar, ["usda:7", "off:123"], [richRow]), "ai-estimate");
  assert.equal(await source(bar, ["usda:999", "off:123"], [richRow]), "ai-estimate");
  assert.equal(await source(bar, ["usda:7", "off:123"], [usdaRow]), "USDA");
  assert.equal(await source({ ...bar, brand: "Acme" }, ["usda:7", "off:123"], [usdaRow]), "ai-estimate");
});

test("a second answer for the same food does not replace the first match", async () => {
  const picks = { picks: [["usda:7"], ["off:123"]].map((ids) => ({ item: 0, ids, grams: 118 })) };
  assert.equal((await run([bar], { picks, hits: [barHit] })).items[0].source, "USDA");
  assert.equal((await run([bar], { picks, rows: [richRow], hits: [barHit] })).items[0].source, "OFF");
});

test("a miss names every rejected match once, without food text", async (t) => {
  const warn = t.mock.method(console, "warn", () => {});
  const hits = [{ ...barHit, nutriments: { "energy-kcal_100g": 400 } }];
  await run([bar], { picks: ranked(["usda:7", "usda:7", "off:123"]), rows: [richRow], hits });
  await run([bar], { picks: ranked(["Secret bar", "usda:7"]), rows: [richRow], hits });
  await run([bar], { picks: ranked(["usda:7", "off:123"]), rows: [richRow], hits: [barHit] });
  assert.deepEqual(warn.mock.calls.map(({ arguments: [text] }) => text), ["usda:7 off:123", "usda:7"].map((ids) =>
    `[Lookup] AI estimate used: rejected ${ids}, kind=packaged, site=null, candidates=2`));
});

test("logs why the estimate was used, without the food's name", async (t) => {
  const warn = t.mock.method(console, "warn", () => {});
  await run([banana], { rows: [] });
  await run([banana], { picks: pick(null) });
  await run([banana], { picks: pick("usda:7"), rows: [richRow] });
  await run([banana], { picks: pick("usda:7") });
  assert.deepEqual(warn.mock.calls.map(({ arguments: [text] }) => text), ["no candidates", "nothing picked", "rejected usda:7"].map((reason, i) =>
    `[Lookup] AI estimate used: ${reason}, kind=generic, site=null, candidates=${i ? 1 : 0}`));
});

const wrap = { ...banana, name: "Chicken wrap", kind: "dish", grams: 200, macros: { ...macros, kcal: 500, protein: 25, fat: 20, carbs: 50 } };
const wrapRow = { ...usdaRow, foodNutrients: [[1008, 306], [1003, 15], [1005, 30]].map(([nutrientId, value]) => ({ nutrientId, value })) };

test("typed calories and macros win over a matched row, which stays linked", async () => {
  const resolve = async (stated: unknown, entry: string | Photo, count = 1) =>
    (await run([{ ...wrap, stated, count }], { picks: pick("usda:7", 200), rows: [wrapRow], entry })).items[0];

  const item = await resolve({ kcal: 450, protein: null }, "chicken wrap, 450 calories");
  assert.deepEqual([item.source, item.confidence, item.qty], ["USDA", 0.9, 200]);
  assert.deepEqual(item.macros, { kcal: 450, protein: 22.1, fat: 18, carbs: 44.1, fiber: 2.7, sugar: 12.6, sodium: 1, potassium: 360 });
  assert.match(item.reasoning.dataSource, /food-details\/7/);
  assert.match(item.reasoning.confidenceAnalysis, /estimated the fat\. You gave the calories\. You gave no amount/);

  const macrosOnly = await resolve({ protein: 40, fat: 12.5 }, "chicken wrap 40g protein 12,5g fat");
  assert.deepEqual([macrosOnly.macros.kcal, macrosOnly.macros.protein, macrosOnly.macros.fat, macrosOnly.macros.carbs], [612, 40, 12.5, 60]);
  assert.match(macrosOnly.reasoning.confidenceAnalysis, /in USDA FoodData Central\. You gave the protein and fat\./);

  const both = await resolve({ kcal: 450, protein: 40 }, "chicken wrap 450 cal 40g protein");
  assert.deepEqual([both.macros.kcal, both.macros.protein, both.macros.carbs], [450, 40, 44.1]);

  for (const [kcal, entry, count] of [[1000, "1,000 calories", 1], [900, "2 wraps, 450 calories each", 2], [200, "2 100 calorie packs", 2]] as const) {
    assert.equal((await resolve({ kcal }, entry, count)).macros.kcal, kcal, entry);
  }
  const photo = { base64: "AAAA", mimeType: "image/jpeg" };
  for (const [kcal, entry] of [[450, "chicken wrap"], [45, "wrap, 450 calories"], [450, photo], ["450", "450"], [30_000, "30000 calories"], [-450, "450"]] as const) {
    const dropped = await resolve({ kcal }, entry);
    assert.equal(dropped.macros.kcal, 612);
    assert.doesNotMatch(dropped.reasoning.confidenceAnalysis, /You gave the/);
  }
});

test("typed calories fix the estimate, with or without a match", async () => {
  const typed = { ...wrap, stated: { kcal: 1200 } };
  const options = { rows: [wrapRow], entry: "wrap 1200 calories", picks: pick("usda:7", 200) };
  assert.equal((await run([wrap], options)).items[0].source, "USDA");
  assert.equal((await run([{ ...typed, macros: { ...wrap.macros, kcal: 300 } }], options)).items[0].source, "USDA");
  const [item] = (await run([typed], { ...options, rows: [] })).items;
  assert.deepEqual([item.source, item.macros.kcal, item.macros.protein], ["ai-estimate", 1200, 60]);
  const [zero] = (await run([{ ...wrap, macros: { ...macros, kcal: 0 }, stated: { kcal: 5 } }], { rows: [], entry: "5 calories" })).items;
  assert.deepEqual([zero.macros.kcal, zero.macros.carbs], [5, 22]);
  const [water] = (await run([{ name: "Water", kind: "water", macros: { water: 250 }, stated: { kcal: 5 } }], { entry: "water 5" })).items;
  assert.equal(water.macros.kcal, 0);
});

test("a weight in a sentence is told apart from grams of a nutrient", () => {
  for (const text of ["it was 200g", "a 6-oz burger", "Whopper, 0.5 lb.", "30g protein, 200 g total", "low fat, 200g"]) assert.ok(mentionsWeight(text), text);
  for (const text of ["it was a Whopper", "30g protein", "10 g of fat", "protein: 30g", "carbs were 20 g", "5g net carbs", "3 large", "450 calories"]) assert.ok(!mentionsWeight(text), text);
});

test("a source that adds nothing to the typed numbers is not linked", async () => {
  const food = { ...burger, stated: { kcal: 1000 } };
  const { items, events } = await run([food], { pages: burgerSite, rows: [], entry: "2 big stacks, 1000 calories" });
  assert.deepEqual([items[0].source, items[0].macros.kcal, events.length], ["ai-estimate", 1000, 0]);
  const other = await run([food], { pages: burgerSite, rows: [], entry: "2 big stacks, 1000 calories", fatSecret: [steakBowl], picks: pick("fs:77", 1) });
  assert.deepEqual([other.items[0].source, other.items[0].macros.kcal, other.items[0].macros.protein], ["FatSecret", 1000, 55]);
});

test("a typed number is read next to commas and dots", async () => {
  for (const [entry, stated] of [
    ["wrap,1100 calories", { kcal: 1100 }], ["wrap 450 cal,30g protein", { kcal: 450, protein: 30 }], ["wrap 1,100 cal", { kcal: 1100 }],
    ["wrap 1.100 cal", { kcal: 1100 }], ["wrap 12,5g fat", { fat: 12.5 }], ["wrap .5g fat", { fat: 0.5 }],
  ] as const) {
    const [item] = (await run([{ ...wrap, stated }], { rows: [], entry })).items;
    assert.deepEqual({ ...item.macros, ...stated }, item.macros, entry);
  }
});

test("a weight does not confirm calories", async () => {
  const kcal = async (entry: string, stated: object) => (await run([{ ...wrap, stated }], { rows: [], entry })).items[0].macros.kcal;
  for (const entry of ["100g rice", "100 g rice", "100-gram wrap", "100ml soup", "100 fl oz soup"]) assert.equal(await kcal(entry, { kcal: 100 }), 500, entry);
  for (const entry of ["100 calories", "100cal", "100 large wrap", "100g wrap, 100 kcal", "wrap 100"]) assert.equal(await kcal(entry, { kcal: 100 }), 100, entry);
  assert.equal((await run([{ ...wrap, stated: { protein: 30 } }], { rows: [], entry: "wrap 30g protein" })).items[0].macros.protein, 30);
});

test("the AI is not credited when every number was typed", async () => {
  const why = async (stated: object) =>
    (await run([{ ...wrap, stated }], { rows: [], entry: "wrap 450 cal 30p 10f 40c" })).items[0].reasoning.confidenceAnalysis;
  assert.match(await why({ kcal: 450, protein: 30, fat: 10, carbs: 40 }), /^You gave the calories, protein, fat and carbs\. You gave no amount/);
  assert.match(await why({ kcal: 450, protein: 30, fat: 10 }), /^No database match was used.* You gave the calories, protein and fat\./);
});

test("one typed total for several foods is shared, not repeated", async () => {
  const named = (kcal: number, stated: object, rest = {}) => ({ ...wrap, macros: { ...wrap.macros, kcal, protein: kcal / 20 }, stated, ...rest });
  const kcals = async (entry: string, foods: unknown[]) => {
    const { items, totals } = await run(foods, { rows: [], entry });
    return [...items.map(({ macros }) => macros.kcal), totals.kcal];
  };
  const pair = (kcal: number) => [named(600, { kcal }), named(400, { kcal })];
  assert.deepEqual(await kcals("burger and fries, 1100 calories", pair(1100)), [660, 440, 1100]);
  assert.deepEqual(await kcals("burger and fries, both 1100 calories", pair(1100)), [660, 440, 1100]);
  assert.deepEqual(await kcals("a, b and c, 1000 calories", Array(3).fill(named(500, { kcal: 1000 }))), [333, 334, 333, 1000]);
  assert.deepEqual(await kcals("a and b, 100 calories", Array(2).fill(named(0, { kcal: 100 }))), [50, 50, 100]);
  assert.deepEqual(await kcals("burger 500 cal and wrap 500 cal", pair(500)), [500, 500, 1000]);
  assert.deepEqual(await kcals("burger and wrap, 500 cal each", pair(500)), [500, 500, 1000]);
  assert.deepEqual(await kcals("2 wraps 450 cal, burger 900 cal", [named(900, { kcal: 900 }, { count: 2 }), named(900, { kcal: 900 })]), [900, 900, 1800]);
  assert.deepEqual(await kcals("burger and fries, 1100 calories", [named(600, { kcal: 700 }), named(400, { kcal: 400 })]), [700, 400, 1100]);
  assert.deepEqual(await kcals("burger and fries, 1100 calories", [named(600, { kcal: 700 }), named(400, { kcal: 300 })]), [600, 400, 1000]);
  const water = { name: "Water", kind: "water", macros: { water: 250 }, stated: { kcal: 500 } };
  assert.deepEqual(await kcals("wrap and water, 500 calories", [named(600, { kcal: 500 }), water]), [500, 0, 500]);

  const { items, totals } = await run([named(600, { protein: 40 }), named(300, { protein: 40 })], { rows: [], entry: "burger and fries, 40g protein" });
  assert.deepEqual([...items.map(({ macros }) => macros.protein), totals.protein], [26.7, 13.3, 40]);
  const matched = await run(pair(1100), { entry: "burger and fries, 1100 calories", rows: [wrapRow], picks: { picks: [0, 1].map((item) => ({ item, ids: ["usda:7"], grams: 200 })) } });
  assert.deepEqual([matched.items[0].source, matched.totals.kcal], ["USDA", 1100]);
});

const acmeBar = { ...bar, name: "Acme oat bar", brand: "Acme", amount: "1", grams: 60, macros: { ...macros, kcal: 240, protein: 6, fat: 9, carbs: 34 } };
const acmeRow = (kcal = 400, more = {}) => ({
  fdcId: 7, description: "OAT BAR", dataType: "Branded", brandName: "ACME", servingSize: 60, servingSizeUnit: "g",
  foodNutrients: [{ nutrientId: 1008, value: kcal }, { nutrientId: 1003, value: 10 }], ...more,
});
const acmeHit = (kcal = 410, more = {}) =>
  ({ code: "123", product_name: "Oat bar", brands: ["xx:Barr", "xx:Acme"], serving_quantity: 60, nutriments: { "energy-kcal_100g": kcal, proteins_100g: 10 }, ...more });
const acmeFs = (kcal = 235, more = {}, weight = {}) => ({
  food_id: "77", food_name: "Oat Bar", brand_name: "Acme Foods", food_url: "https://foods.fatsecret.com/oat-bar",
  servings: { serving: { serving_id: "1", serving_description: "1 bar", calories: String(kcal), protein: "6", fat: "9", carbohydrate: "34", ...weight } }, ...more,
});
const usdaLink = "[USDA FoodData Central](https://fdc.nal.usda.gov/food-details/7/nutrients)";
const offLink = "[Open Food Facts](https://world.openfoodfacts.org/product/123)";
const fsLink = "[FatSecret](https://foods.fatsecret.com/oat-bar)";
const agreeing = async (options: Parameters<typeof run>[1] & { ids?: string[]; match?: string; grams?: number } = {}, changes = {}) => {
  const { ids = ["usda:7", "fs:77", "off:123"], match, grams = 60, ...rest } = options;
  const { items: [item], events } = await run([{ ...acmeBar, ...changes }],
    { picks: ranked(ids, match, grams), rows: [acmeRow()], hits: [acmeHit()], fatSecret: [acmeFs()], ...rest });
  return { item, links: item.reasoning.dataSource, why: item.reasoning.confidenceAnalysis, hosts: events[0]?.map(({ host }) => host) };
};

test("lists other sources that agree, the number's own first", async () => {
  const { item, links, why, hosts } = await agreeing();
  assert.equal(links, [usdaLink, fsLink, offLink].join(" "));
  assert.deepEqual([item.source, item.macros.kcal, item.confidence], ["USDA", 240, 0.9]);
  assert.match(why, /^The numbers were matched to “OAT BAR” in USDA FoodData Central\. FatSecret and Open Food Facts list about the same calories\. [^\n]*\n\n/);
  assert.deepEqual(hosts, ["fdc.nal.usda.gov", "foods.fatsecret.com", "world.openfoodfacts.org"]);
  const two = await agreeing({ ids: ["off:123", "usda:7"] });
  assert.equal(two.links, `${offLink} ${usdaLink}`);
  assert.equal(two.item.confidence, 0.85);
  assert.match(two.why, /USDA FoodData Central lists about the same calories\./);
});

test("a source with other calories is listed with its own number", async () => {
  for (const [kcal, says] of [[440, "lists about the same calories"], [441, "also lists this food, but its calories may differ"], [360, "lists about the same calories"], [359, "also lists this food, but its calories may differ"]] as const) {
    const { links, why, item } = await agreeing({ ids: ["usda:7", "off:123"], hits: [acmeHit(kcal, { nutriments: { "energy-kcal_100g": kcal } })] });
    assert.deepEqual([links, item.macros.kcal, item.confidence], [`${usdaLink} ${offLink}`, 240, 0.9]);
    assert.ok(why.includes(`Open Food Facts ${says}`), why);
  }
  const mixed = await agreeing({ fatSecret: [acmeFs(300, {}, { protein: "10", fat: "13", carbohydrate: "36" })] });
  assert.equal(mixed.links, [usdaLink, fsLink, offLink].join(" "));
  assert.match(mixed.why, /Open Food Facts lists about the same calories\. FatSecret also lists this food, but its calories may differ\./);
});

test("a plain food is also searched in FatSecret, and USDA keeps the number", async () => {
  const rows = [acmeFs(108, { food_name: "Banana", brand_name: undefined, food_url: "https://foods.fatsecret.com/banana" }, { protein: "1", fat: "0", carbohydrate: "27", metric_serving_amount: "118", metric_serving_unit: "g" })];
  const { items: [item], searches } = await run([banana], { picks: ranked(["usda:7", "fs:77"], "same", 118), fatSecret: rows });
  assert.ok(searches.includes("fatsecret"));
  assert.deepEqual([item.source, item.macros.kcal], ["USDA", 105]);
  assert.equal(item.reasoning.dataSource, `${usdaLink} [FatSecret](https://foods.fatsecret.com/banana)`);
});

test("an extra source must pass the checks, be a new provider and follow the winner", async () => {
  const wrongMacros = acmeHit(400, { nutriments: { "energy-kcal_100g": 400, proteins_100g: 1, fat_100g: 1, carbohydrates_100g: 1 } });
  assert.equal((await agreeing({ ids: ["usda:7", "off:123"], hits: [wrongMacros] })).links, usdaLink);
  assert.equal((await agreeing({ ids: ["usda:7", "usda:8", "off:123"], rows: [acmeRow(), acmeRow(400, { fdcId: 8 })] })).links, `${usdaLink} ${offLink}`);
  assert.equal((await agreeing({ rows: [acmeRow(850)] })).links, `${fsLink} ${offLink}`);
  assert.equal((await agreeing({ ids: ["usda:7", "off:999", "usda:7"] })).links, usdaLink);
});

test("another brand, a close match and a general match get no extra sources", async () => {
  const pair = ["usda:7", "off:123"];
  for (const brands of [["xx:Other"], undefined]) {
    assert.equal((await agreeing({ ids: pair, hits: [acmeHit(400, { brands })] })).links, usdaLink);
  }
  const named = acmeHit(400, { brands: undefined, product_name: "Acme oat bar" });
  assert.equal((await agreeing({ ids: pair, hits: [named] })).links, `${usdaLink} ${offLink}`);
  assert.equal((await agreeing({ ids: pair }, { brand: null })).links, usdaLink);
  const plain = { dataType: "SR Legacy", brandName: undefined };
  const general = await agreeing({ ids: pair, rows: [acmeRow(400, plain)] });
  assert.deepEqual([general.links, general.item.confidence], [usdaLink, 0.8]);
  const close = { ids: pair, rows: [acmeRow(400, plain)], hits: [acmeHit(400, { brands: undefined })] };
  assert.equal((await agreeing(close, { brand: null })).links, `${usdaLink} ${offLink}`);
  assert.equal((await agreeing({ ...close, match: "close" }, { brand: null })).links, usdaLink);
});

test("servings and weights are compared without the AI's guessed grams", async () => {
  const guess = { grams: 80 };
  assert.equal((await agreeing({ ids: ["usda:7", "fs:77"], grams: 80 }, guess)).links, `${usdaLink} ${fsLink}`);
  assert.equal((await agreeing({ ids: ["fs:77", "usda:7"] }, guess)).links, `${fsLink} ${usdaLink}`);
  assert.equal((await agreeing({ ids: ["fs:77", "usda:7"] }, { count: 2, grams: 90, macros: { ...acmeBar.macros, kcal: 480 } })).links, `${fsLink} ${usdaLink}`);
  // At the guessed 80 g this row has 240 kcal, but its 60 g bar has 180.
  assert.match((await agreeing({ ids: ["fs:77", "usda:7"], rows: [acmeRow(300)] }, { grams: 80 })).why, /USDA FoodData Central also lists this food/);
  assert.match((await agreeing({ ids: ["usda:7", "fs:77"], rows: [acmeRow(300)] }, { grams: 80 })).why, /FatSecret also lists this food/);
  for (const ids of [["fs:77", "usda:7"], ["usda:7", "fs:77"]]) {
    const unsized = { ids, rows: [acmeRow(400, { servingSize: undefined })] };
    assert.equal((await agreeing(unsized)).links.split("](").length, 2);
  }
  const low = { macros: { ...macros, kcal: 5 } };
  assert.equal((await agreeing({ ids: ["fs:77", "usda:7"], rows: [acmeRow(8, { servingSize: undefined })],
    fatSecret: [acmeFs(5, {}, { protein: "0", fat: "0", carbohydrate: "1" })] }, low)).links, fsLink);
});

test("a FatSecret search that hangs barely delays a plain food and leaves time for the pick", async () => {
  for (const [leftMs, maxMs] of [[9000, 2500], [2000, 1000]]) {
    const started = Date.now();
    const { items } = await resolveFoods(parseFoods([banana], ""), "", {
      ask: async () => ({ json: pick("usda:7"), tokens: 1 }),
      cache: { get: async () => null, set: async () => {} },
      usdaKey: "key",
      fatSecret: () => new Promise(() => {}),
      onSources: () => {},
      fetchFn: async () => Response.json({ foods: [usdaRow] }),
      fetchPage: async () => null,
    }, started + leftMs);
    assert.equal(items[0].source, "USDA");
    assert.ok(Date.now() - started < maxMs, `${leftMs}`);
  }
});

test("typed calories do not change which sources agree", async () => {
  const { item, links, why } = await agreeing({ entry: "acme oat bar 300 calories" }, { stated: { kcal: 300 } });
  assert.deepEqual([item.macros.kcal, links], [300, [usdaLink, fsLink, offLink].join(" ")]);
  assert.match(why, /FatSecret and Open Food Facts list about the same calories as this match\. .*You gave the calories\./);
});

test("an agreeing source never pushes out another food's own source", async () => {
  const names = ["one", "two"];
  const foods = names.map((name) => ({ ...burger, name: "Big Stack", brand: name, brandDomain: `${name}.com` }));
  const pages = Object.fromEntries(names.flatMap((name) => {
    const page = `https://www.${name}.com/menu/big-stack`;
    return [[`https://www.${name}.com/sitemap.xml`, `<loc>${page}</loc>`], [page, "<p>Big Stack has 550 calories</p>"]];
  }));
  const picks = { picks: [{ item: 0, ids: ["usda:7", "fs:77", "off:123"], match: "same", grams: 60 }] };
  const { items, events } = await run([acmeBar, ...foods], { picks, pages, rows: [acmeRow()], hits: [acmeHit()], fatSecret: [acmeFs()] });
  assert.equal(items[0].reasoning.dataSource, [usdaLink, fsLink, offLink].join(" "));
  const hosts = events[0].map(({ host }) => host);
  assert.equal(hosts.length, 4);
  for (const host of ["fdc.nal.usda.gov", "www.one.com", "www.two.com"]) assert.ok(hosts.includes(host), host);
});

test("a typed weight is not compared with an item of unknown weight", async () => {
  const typed = { amount: "75g", grams: 75, macros: { ...acmeBar.macros, kcal: 300 } };
  const item = await agreeing({ ids: ["fs:77", "usda:7", "off:123"], grams: 75 }, typed);
  assert.equal(item.links, fsLink);
  assert.doesNotMatch(item.why, /about the same calories/);
  assert.equal((await agreeing({ ids: ["usda:7", "off:123"], grams: 75 }, typed)).links, `${usdaLink} ${offLink}`);
});
