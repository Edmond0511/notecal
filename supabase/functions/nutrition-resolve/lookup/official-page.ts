import { safeFetch } from "./safe-fetch.ts";
import type { SiteCache } from "./site-cache.ts";
import type { Candidate, LookupFood } from "./types.ts";

interface Reading {
  macros: Candidate["macros"];
  servingGrams: number | null;
}

const DAY_MS = 86_400_000;
const REQUEST_BUDGET_MS = 3300;
const MAX_SITEMAPS_PER_ROUND = 4;
const MAX_SITEMAP_BYTES = 3_000_000;
const MAX_PAGE_BYTES = 1_500_000;
const MAX_CACHED_URLS = 15_000;
const MAX_CALORIE_VALUES = 100;

const PRODUCT_SEGMENT = /^(menu|menu-items?|products?|foods?|drinks?|items?)$/;
const LOCALE_SEGMENT = /^[a-z]{2}([-_][a-z]{2})?$/;
const US_ENGLISH = /^(us|en|en[-_]us)$/;
const PRODUCT_SITEMAP = /menu|product|food|item/;
const OTHER_SITEMAP = /location|restaurant|store|shop|news|press|blog|post|faq|legal|image|video|career|job/;
const FILLER_WORDS = new Set(["a", "an", "the", "of", "with", "and", "n", "in"]);

export async function findOfficialPage(
  food: LookupFood,
  cache: SiteCache,
  fetchPage: typeof safeFetch = safeFetch,
): Promise<{ candidate: Candidate; html: string } | null> {
  const domain = food.brandDomain?.toLowerCase().replace(/^www\./, "") ?? "";
  if (!/^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(domain)) return null;

  const main = `${domain.split(".")[0]}.com`;
  let movedTo: string | null = null;
  const deadline = Date.now() + REQUEST_BUDGET_MS;
  const load = async (url: string, maxBytes: number) => {
    const timeoutMs = deadline - Date.now();
    if (timeoutMs <= 0) throw new Error("out of time");
    const page = await fetchPage(url, { maxBytes, timeoutMs });
    if (!page && Date.now() >= deadline) throw new Error("out of time");
    // Some sites send visitors to another country's site, whose numbers differ. A move to the .com is fine.
    if (page && !isOnSite(page.url, domain)) {
      if (domain !== main && isOnSite(page.url, main)) movedTo = main;
      throw new Error(movedTo ? `moved to ${movedTo}` : "left the site");
    }
    return page && { ...page, text: new TextDecoder().decode(page.body) };
  };

  try {
    const wanted = wordKey(food.name, food.brand);
    if (!wanted) return null;
    const urls = await productUrls(domain, cache, load);
    const match = pickUrl(urls, wanted, food.brand);
    if (!match) return null;

    const page = await load(match, MAX_PAGE_BYTES);
    if (!page?.contentType.includes("html") || !isUsEnglish(page.url)) return null;
    if (!pickUrl([page.url], wanted, food.brand)) return null;
    const structured = readStructuredData(page.text, wanted, food.brand);
    const reading = structured.length > 0
      ? onlyReading(structured)
      : readVisibleText(visibleText(page.text), wanted);
    if (!reading) return null;

    const candidate: Candidate = {
      id: `page:${page.url}`,
      tier: "official",
      name: food.name,
      brand: food.brand,
      url: page.url,
      basis: "item",
      ...reading,
      portions: [],
    };
    return { candidate, html: page.text };
  } catch (error) {
    console.warn(`findOfficialPage ${domain}: ${error instanceof Error ? error.message : "failed"}`);
    return movedTo ? findOfficialPage({ ...food, brandDomain: movedTo }, cache, fetchPage) : null;
  }
}

type Load = (url: string, maxBytes: number) => Promise<{ url: string; text: string } | null>;

async function productUrls(domain: string, cache: SiteCache, load: Load): Promise<string[]> {
  const key = `sitemap:${domain}`;
  const cached = await cache.get(key);
  if (cached) {
    const urls: string[] = JSON.parse(cached.value);
    if (Date.now() - cached.fetchedAt < (urls.length ? 7 : 1) * DAY_MS) return urls;
  }

  let urls = await discoverUrls(`https://www.${domain}`, domain, load);
  if (urls.length === 0) urls = await discoverUrls(`https://${domain}`, domain, load);
  await cache.set(key, JSON.stringify(urls));
  return urls;
}

async function discoverUrls(origin: string, domain: string, load: Load): Promise<string[]> {
  const robots = await load(`${origin}/robots.txt`, 200_000);
  const listed = (robots?.text ?? "").split("\n")
    .flatMap((line) => line.match(/^\s*sitemap:\s*(\S+)/i)?.[1] ?? []);
  let urls = await readSitemaps(listed, domain, load);
  if (urls.length === 0) urls = await readSitemaps([`${origin}/sitemap.xml`], domain, load);
  if (urls.length > 0) return urls;

  const home = await load(`${origin}/`, MAX_PAGE_BYTES);
  const locale = home && new URL(home.url).pathname.replace(/\.html?$|\/$/, "");
  if (!home || !locale) return [];
  return readSitemaps([new URL(`${locale}/sitemap.xml`, home.url).href], domain, load);
}

async function readSitemaps(start: string[], domain: string, load: Load): Promise<string[]> {
  const products = new Set<string>();
  const seen = new Set<string>();
  let sitemaps = start;
  for (let round = 0; round < 3 && sitemaps.length > 0; round++) {
    const batch = [...new Set(sitemaps)]
      .filter((url) => !seen.has(url) && isOnSite(url, domain) && isUsEnglish(url))
      .filter((url) => listsProducts(url) || !OTHER_SITEMAP.test(sitemapTopic(url)))
      .sort((a, b) => Number(listsProducts(b)) - Number(listsProducts(a)))
      .slice(0, MAX_SITEMAPS_PER_ROUND);
    batch.forEach((url) => seen.add(url));
    const pages = await Promise.all(batch.map((url) => load(url, MAX_SITEMAP_BYTES)));
    sitemaps = [];
    for (const url of pages.flatMap((page) => (page ? locations(page.text) : []))) {
      if (!isOnSite(url, domain)) continue;
      if (new URL(url).pathname.endsWith(".xml")) sitemaps.push(url);
      else if (isUsEnglish(url) && segments(url).slice(0, -1).some((s) => PRODUCT_SEGMENT.test(s))) {
        products.add(url);
      }
    }
  }
  return [...products].slice(0, MAX_CACHED_URLS);
}

function listsProducts(sitemapUrl: string): boolean {
  return PRODUCT_SITEMAP.test(sitemapTopic(sitemapUrl));
}

// "sitemap" itself contains "item".
function sitemapTopic(url: string): string {
  return new URL(url).pathname.replaceAll("sitemap", "");
}

function locations(xml: string): string[] {
  return xml.split("<loc>").slice(1).map((part) =>
    part.slice(0, part.indexOf("</loc>")).replace("<![CDATA[", "").replace("]]>", "")
      .replaceAll("&amp;", "&").trim()
  );
}

function isOnSite(url: string, domain: string): boolean {
  if (!URL.canParse(url)) return false;
  const { protocol, hostname } = new URL(url);
  return protocol === "https:" && (hostname === domain || hostname.endsWith(`.${domain}`));
}

function segments(url: string): string[] {
  return new URL(url).pathname.toLowerCase().split("/").filter(Boolean);
}

function isUsEnglish(url: string): boolean {
  return segments(url).every((s) => !LOCALE_SEGMENT.test(s) || US_ENGLISH.test(s));
}

export function wordKey(text: string, brand: string | null): string {
  const plain = (value: string) =>
    ` ${value.normalize("NFD").toLowerCase().replace(/[\u0300-\u036f'’®™]/g, "").replace(/[^a-z0-9]+/g, " ").trim()} `;
  const brandWords = plain(brand ?? "");
  let words = plain(text);
  if (brandWords.trim()) words = words.replace(brandWords, " ");
  return words.replace(" french fries ", " fries ").split(" ")
    .filter((word) => word && !FILLER_WORDS.has(word))
    .map((word) => word.replace(/s$/, ""))
    .sort().join(" ");
}

function pickUrl(urls: string[], wanted: string, brand: string | null): string | null {
  const paths = urls.map((url) => ({
    url,
    parts: segments(url).map((s) => s.replace(/\.html?$/, "").replace(/-\d{5,}$/, "")),
  }));
  for (const depth of [1, 2]) {
    const matches = paths.filter(({ url, parts }) =>
      wordKey(parts.slice(-depth).join(" "), brand) === wanted &&
      !urls.some((other) => other.startsWith(`${url.replace(/\/$/, "")}/`) && other !== url)
    );
    if (matches.length > 0) return matches.length === 1 ? matches[0].url : null;
  }
  return null;
}

function readStructuredData(html: string, wanted: string, brand: string | null): Reading[] {
  const found: Reading[] = [];
  const visit = (node: unknown) => {
    if (typeof node !== "object" || node === null) return;
    const { name, nutrition } = node as { name?: unknown; nutrition?: Record<string, unknown> };
    if (nutrition && wordKey(String(name ?? ""), brand) === wanted) {
      const reading = fromNutrition(nutrition);
      if (reading) found.push(reading);
    }
    Object.values(node).forEach(visit);
  };

  for (const part of html.split("application/ld+json").slice(1)) {
    try {
      visit(JSON.parse(part.slice(part.indexOf(">") + 1, part.indexOf("</script"))));
    } catch {
      continue;
    }
  }
  return found;
}

function fromNutrition(nutrition: Record<string, unknown>): Reading | null {
  const calories = String(nutrition.calories ?? "").match(/^\s*([\d,]+(?:\.\d+)?)\s*(k?cal(orie)?s?)?\s*$/i);
  const serving = String(nutrition.servingSize ?? "");
  if (!calories || /^\s*100\s?(g|ml)/i.test(serving)) return null;
  const grams = (value: unknown) => toNumber(String(value ?? "").match(/^\s*([\d.]+)\s*g?\s*$/i)?.[1]);
  return {
    macros: withMacros(toNumber(calories[1])!, {
      protein: grams(nutrition.proteinContent),
      fat: grams(nutrition.fatContent),
      carbs: grams(nutrition.carbohydrateContent),
    }),
    servingGrams: toNumber(serving.match(/([\d.]+)\s?g\b/i)?.[1]) ?? null,
  };
}

function visibleText(html: string): string {
  let text = "";
  let position = 0;
  while (position < html.length) {
    const open = html.indexOf("<", position);
    if (open < 0) return text + html.slice(position);
    text += `${html.slice(position, open)} `;
    if (html.startsWith("<!--", open)) {
      position = after(html, "-->", open);
      continue;
    }
    const hidden = html.slice(open + 1, open + 10).match(/^(script|style|svg|noscript|template)\b/i)?.[1];
    position = hidden ? after(html, `</${hidden}`, open) : open;
    position = tagEnd(html, position);
  }
  return text;
}

function after(text: string, marker: string, from: number): number {
  const index = text.indexOf(marker, from);
  return index < 0 ? text.length : index + marker.length;
}

function tagEnd(html: string, from: number): number {
  let quote = "";
  for (let i = from; i < html.length; i++) {
    const char = html[i];
    if (quote) {
      if (char === quote) quote = "";
    } else if (char === ">") return i + 1;
    else if ((char === '"' || char === "'") && /[=\s]/.test(html[i - 1])) quote = char;
  }
  return html.length;
}

const NUMBER = String.raw`(\d{1,3}(?:,\d{3})+|\d{1,5}(?:\.\d+)?)`;
const CALORIES = new RegExp(
  String.raw`(?<![\d.,])${NUMBER}\s?(?:kcal|calories|cals?)\b|(?<!\d\s?)\b(?:calories|kcal\)?):? ${NUMBER}(?![\d.,]*\s?(?:g|mg|%|kcal|cals?|calories|kj)(?![a-z]))`,
  "gi",
);
const RELATED = /you (may|might) also (like|love|enjoy)|other popular|related (items|products)|pairs? (it )?(well )?with|people also/i;

function readVisibleText(raw: string, wanted: string): Reading | null {
  const page = raw.replace(/&nbsp;|&#160;|&#xa0;/gi, " ").replace(/\s+/g, " ");
  const related = page.search(RELATED);
  const text = related < 0 ? page : page.slice(0, related);
  if (/per 100\s?(g|ml)\b/i.test(text)) return readPortionTable(text);

  const panels: Reading[] = [];
  const mentions: Reading[] = [];
  let isNamed = false;
  let count = 0;
  for (const match of text.matchAll(CALORIES)) {
    if (++count > MAX_CALORIE_VALUES) return null;
    const before = text.slice(Math.max(0, match.index - 150), match.index);
    const rest = text.slice(match.index + match[0].length, match.index + 600);
    const kcal = toNumber(match[1] ?? match[2])!;
    if (kcal === 2000 || /^ (a|per|each) day|^ from fat/i.test(rest)) continue;
    if (/(\badds?|\bextra|\bplus|\+|\bup to|\bunder)\s*$/i.test(before)) continue;
    if (/\d\s?(-|–|to)\s?$/.test(before)) return null;

    const macros = withMacros(kcal, {
      protein: gramsAfter(rest, "protein") ?? toNumber(rest.match(/^ and ([\d.]+)\s?g of protein/i)?.[1]),
      fat: gramsAfter(rest, "(?:total )?fat"),
      carbs: gramsAfter(rest, "(?:total )?carb(?:ohydrate)?s?"),
    });
    const isPanel = [macros.protein, macros.fat, macros.carbs].every((v) => v !== undefined);
    (isPanel ? panels : mentions).push({ macros, servingGrams: null });
    const nearby = wordKey(`${before} ${rest.slice(0, 150)}`, null).split(" ");
    isNamed ||= wanted.split(" ").every((word) => nearby.includes(word));
  }
  if (panels.length > 0) return onlyReading(panels);
  return isNamed ? onlyReading(mentions) : null;
}

function readPortionTable(text: string): Reading | null {
  const portion = String.raw`per (?:portion|serving|item)(?: \(([\d.]+)\s?g\))?`;
  const header = text.match(new RegExp(String.raw`(per 100\s?(?:g|ml)) ${portion}|${portion} per 100\s?(?:g|ml)`, "i"));
  if (!header) return null;
  const column = header[1] ? 2 : 1;
  const rows = text.slice(header.index! + header[0].length, header.index! + 1000);
  const cell = (label: string, unit: string) =>
    toNumber(rows.match(new RegExp(String.raw`\b${label} ([\d.]+)\s?${unit} ([\d.]+)\s?${unit}\b`, "i"))?.[column]);

  const kcal = cell("(?:energy|kcal|calories)", "kcal");
  if (!kcal) return null;
  return {
    macros: withMacros(kcal, {
      protein: cell("protein", "g"),
      fat: cell("fat", "g"),
      carbs: cell("carbohydrates?", "g"),
    }),
    servingGrams: toNumber(header[2] ?? header[3]) ?? null,
  };
}

function gramsAfter(text: string, label: string): number | undefined {
  return toNumber(text.match(new RegExp(String.raw`\b${label}:? ([\d.]+)\s?g\b`, "i"))?.[1]);
}

function withMacros(kcal: number, macros: Partial<Candidate["macros"]>): Candidate["macros"] {
  const known = Object.entries(macros).filter(([, value]) => value !== undefined);
  return { kcal, ...Object.fromEntries(known) };
}

// Zero is usually a placeholder that a script fills in later.
function onlyReading(readings: Reading[]): Reading | null {
  const values = new Set(readings.map((reading) => reading.macros.kcal));
  return values.size === 1 && !values.has(0) ? readings[0] : null;
}

function toNumber(value: string | undefined): number | undefined {
  const number = value === undefined ? NaN : Number(value.replaceAll(",", ""));
  return Number.isFinite(number) ? number : undefined;
}
