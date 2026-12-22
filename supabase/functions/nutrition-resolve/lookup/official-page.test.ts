import assert from "node:assert/strict";
import { test } from "node:test";
import { findOfficialPage } from "./official-page.ts";
import type { LookupFood } from "./types.ts";

const DAY_MS = 86_400_000;
const SITE = "https://www.burgerhut.com";
const PAGE = `${SITE}/menu/big-stack`;

const bigStack: LookupFood = {
  name: "Burger Hut big stack",
  brand: "Burger Hut",
  kind: "restaurant",
  query: "big stack",
  amount: null,
  count: 1,
  grams: 200,
  estimate: { kcal: 550, protein: 25, fat: 30, carbs: 45 },
  brandDomain: "burgerhut.com",
};

const sitemap = (...urls: string[]) => urls.map((url) => `<url><loc>${url}</loc></url>`).join("");
const jsonLd = (data: unknown) => `<script type="application/ld+json">${JSON.stringify(data)}</script>`;

function setup(pages: Record<string, string>, redirects: Record<string, string> = {}) {
  const entries = new Map<string, { value: string; fetchedAt: number }>();
  const requests: string[] = [];
  const cache = {
    get: async (key: string) => entries.get(key) ?? null,
    set: async (key: string, value: string) => void entries.set(key, { value, fetchedAt: Date.now() }),
  };
  const fetchPage = async (requested: string) => {
    requests.push(requested);
    const url = redirects[requested] ?? requested;
    if (pages[url] === undefined) return null;
    return { url, contentType: "text/html", body: new TextEncoder().encode(pages[url]) };
  };
  const find = (changes: Partial<LookupFood> = {}) =>
    findOfficialPage({ ...bigStack, ...changes }, cache, fetchPage);
  return { entries, requests, find };
}

const readPage = async (html: string) => {
  const { find } = setup({ [`${SITE}/sitemap.xml`]: sitemap(PAGE), [PAGE]: html });
  return (await find())?.candidate ?? null;
};
const readKcal = async (html: string) => (await readPage(html))?.macros.kcal ?? null;

const pick = async (name: string, ...urls: string[]) => {
  const html = `<p>${name} has 500 calories</p>`;
  const pages = Object.fromEntries(urls.map((url) => [url, html]));
  const { find } = setup({ [`${SITE}/sitemap.xml`]: sitemap(...urls), ...pages });
  return (await find({ name }))?.candidate.url ?? null;
};

test("reads structured data into an official candidate", async () => {
  const html = jsonLd({
    "@graph": [{
      name: "Big Stack®",
      nutrition: {
        calories: "1,080 calories",
        proteinContent: "25 g",
        fatContent: "30g",
        servingSize: "1 burger (210 g)",
      },
    }, { name: "Bacon Big Stack", nutrition: { calories: "700" } }],
  }) + "<p>Big Stack 0 Cal</p>";
  assert.deepEqual(await readPage(html), {
    id: `page:${PAGE}`,
    tier: "official",
    name: "Burger Hut big stack",
    brand: "Burger Hut",
    url: PAGE,
    basis: "item",
    macros: { kcal: 1080, protein: 25, fat: 30 },
    servingGrams: 210,
    portions: [],
  });
});

test("reads calories from visible text", async () => {
  const sentence = "<p>There are 580 calories and 25g of protein in a Big Stack.</p>";
  const noise = `<script>var a = "Big Stack 900 calories"</script><p data-x="<b>90 Cal</b>">Beans | Adds 60 Cal</p>
    <p>2,000 calories a day is used for general advice.</p><h2>You may also like</h2><p>Fries 320 Cal</p>`;
  assert.deepEqual((await readPage(sentence + noise))?.macros, { kcal: 580, protein: 25 });

  const panel = `<p>Calories</p><p>420</p><p>Total Fat 16g</p><p>Total Carbohydrates 41g</p><p>Protein 29g</p>
    <p>Spicy one 450 Cal per Sandwich</p>`;
  assert.deepEqual((await readPage(panel))?.macros, { kcal: 420, protein: 29, fat: 16, carbs: 41 });
});

test("reads the portion column of a per 100 g table, whichever comes first", async () => {
  const hundredFirst = `<th>Per 100g</th><th>Per portion (103g)</th><td>Energy kcal</td><td>337kcal</td>
    <td>347kcal</td><td>Fat</td><td>23g</td><td>24g</td>`;
  const portionFirst = `<th>Per portion (103g)</th><th>Per 100g</th><td>Energy</td><td>347kcal</td>
    <td>337kcal</td><td>Fat</td><td>24g</td><td>23g</td>`;
  for (const html of [hundredFirst, portionFirst]) {
    const candidate = await readPage(html);
    assert.deepEqual(candidate?.macros, { kcal: 347, fat: 24 });
    assert.equal(candidate?.servingGrams, 103);
  }
});

test("returns null when no value is clearly the item's", async () => {
  assert.equal(await readKcal("<p>Big Stack small 400 calories, large 600 calories</p>"), null);
  assert.equal(await readKcal("<p>Big Stack 400-600 calories</p>"), null);
  assert.equal(await readKcal("<p>Big Stack 0 Cal</p>"), null);
  assert.equal(await readKcal("<p>Big Stack energy per 100g: 337 kcal</p>"), null);
  assert.equal(await readKcal("<p>Big Stack 1457 kJ</p>"), null);
  assert.equal(await readKcal(`<p>Big Stack</p>${"<p>lorem ipsum</p>".repeat(40)}<p>Fries 320 Cal</p>`), null);
  assert.equal(
    await readKcal(jsonLd({ name: "Big Stack", nutrition: { calories: 250, servingSize: "100 g" } })),
    null,
  );
});

test("picks only the page whose words match the food", async () => {
  const meal = `${SITE}/menu/big-stack-meal`;
  const bacon = `${SITE}/menu/bacon-big-stack`;
  const id = `${SITE}/us/en-us/product/big-stack-1000446.html`;
  assert.equal(await pick("big stack", meal, id, bacon), id);
  assert.equal(await pick("big stack", meal, bacon), null);
  assert.equal(await pick("big stack", `${PAGE}/`, `${PAGE}/bacon-big-stack`), null);
  assert.equal(await pick("big stack", PAGE, `${SITE}/food/big-stack`), null);
  assert.equal(await pick("big stack", `${SITE}/news/big-stack`, `${SITE}/ca/en-ca/product/big-stack`), null);
  const fries = `${SITE}/menu/medium-french-fries`;
  assert.equal(await pick("medium fries", fries, `${SITE}/menu/large-french-fries`), fries);
  assert.equal(await pick("glazed donut", `${SITE}/menu/donuts/glazed`), `${SITE}/menu/donuts/glazed`);
});

test("follows robots.txt and sitemap indexes, skipping other countries and shops", async () => {
  const { find, requests } = setup({
    [`${SITE}/robots.txt`]: `Sitemap: ${SITE}/fr/fr-fr/sitemap.xml\nSitemap: ${SITE}/index.xml\nSitemap: https://evil.com/a.xml`,
    [`${SITE}/index.xml`]: sitemap(
      ...[1, 2, 3, 4].map((n) => `${SITE}/location-sitemap${n}.xml`),
      `${SITE}/menu-item-sitemap.xml`,
    ),
    [`${SITE}/menu-item-sitemap.xml`]: sitemap(PAGE),
    [PAGE]: "Big Stack 580 calories",
  });
  assert.equal((await find())?.candidate.macros.kcal, 580);
  assert.deepEqual(requests, ["robots.txt", "index.xml", "menu-item-sitemap.xml", "menu/big-stack"].map((path) => `${SITE}/${path}`));
});

test("finds the sitemap beside the homepage's locale path", async () => {
  const page = `${SITE}/us/en-us/product/big-stack.html`;
  const { find } = setup({
    [`${SITE}/us/en-us.html`]: "home",
    [`${SITE}/us/en-us/sitemap.xml`]: sitemap(page),
    [page]: "Big Stack 580 calories",
  }, { [`${SITE}/`]: `${SITE}/us/en-us.html` });
  assert.equal((await find())?.candidate.url, page);
});

test("caches product links for 7 days and an empty result for 1", async () => {
  const { find, entries, requests } = setup({ [PAGE]: "Big Stack 580 calories" });
  const key = "sitemap:burgerhut.com";
  assert.equal(await find(), null);
  assert.equal(entries.get(key)?.value, "[]");

  requests.length = 0;
  await find();
  assert.deepEqual(requests, []);
  entries.set(key, { value: "[]", fetchedAt: Date.now() - 2 * DAY_MS });
  await find();
  assert.notEqual(requests.length, 0);

  requests.length = 0;
  entries.set(key, { value: JSON.stringify([PAGE]), fetchedAt: Date.now() - 6 * DAY_MS });
  assert.equal((await find())?.candidate.macros.kcal, 580);
  assert.deepEqual(requests, [PAGE]);
});

test("gives up without caching when the site sends us to another domain", async () => {
  const { find, entries } = setup({ "https://www.burgerhut.ca/": "home" }, {
    [`${SITE}/robots.txt`]: "https://www.burgerhut.ca/",
  });
  assert.equal(await find(), null);
  assert.equal(entries.size, 0);
});

test("ignores a missing or malformed domain", async () => {
  const { find, requests } = setup({});
  for (const brandDomain of [null, "localhost", "a.com/path", "user@a.com"]) {
    assert.equal(await find({ brandDomain }), null);
  }
  assert.deepEqual(requests, []);
});

test("follows a brand's move to its .com but not to another country's site", async () => {
  const pages = {
    [`${SITE}/robots.txt`]: "",
    [`${SITE}/sitemap.xml`]: sitemap(PAGE),
    [PAGE]: "<p>Big Stack has 550 calories</p>",
    "https://www.burgerhut.ca/robots.txt": "",
  };
  const moved = setup(pages, { "https://www.burgerhut.co.uk/robots.txt": `${SITE}/robots.txt` });
  assert.equal((await moved.find({ brandDomain: "burgerhut.co.uk" }))?.candidate.url, PAGE);
  const abroad = setup(pages, { [`${SITE}/robots.txt`]: "https://www.burgerhut.ca/robots.txt" });
  assert.equal(await abroad.find(), null);
});
