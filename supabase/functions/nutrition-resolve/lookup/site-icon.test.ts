import assert from "node:assert/strict";
import { test } from "node:test";
import { deflateSync, inflateSync } from "node:zlib";
import type { safeFetch } from "./safe-fetch.ts";
import { siteIcon } from "./site-icon.ts";

const PAGE = "https://a.com/menu/burger";
const DAY = 24 * 60 * 60 * 1000;

function chunk(type: string, data: Uint8Array): Buffer {
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  return Buffer.concat([length, Buffer.from(type), data, Buffer.alloc(4)]);
}

function png(width: number, height = width, pixel = (x: number, _y: number) => [x, 0, 0, 255]): Buffer {
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width);
  header.writeUInt32BE(height, 4);
  header.set([8, 6], 8);
  const rows = Array.from({ length: height }, (_, y) => [
    0,
    ...Array.from({ length: width }, (_, x) => pixel(x, y)).flat(),
  ]);
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk("IHDR", header),
    chunk("IDAT", deflateSync(Buffer.from(rows.flat()))),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

/** One 32 px, 24-bit image: blue, with a red bottom-left pixel and a clear top-left one. */
function ico(): Buffer {
  const image = Buffer.alloc(40 + 32 * 96 + 32 * 4);
  image.writeUInt32LE(40);
  image.writeInt32LE(32, 4);
  image.writeInt32LE(64, 8);
  image.writeUInt16LE(24, 14);
  for (let at = 40; at < 40 + 32 * 96; at += 3) image[at] = 255;
  image.set([0, 0, 255], 40);
  image[40 + 32 * 96 + 31 * 4] = 0x80;
  const head = Buffer.alloc(22);
  head.set([0, 0, 1, 0, 1, 0, 32, 32]);
  head.writeUInt16LE(24, 12);
  head.writeUInt32LE(image.length, 14);
  head.writeUInt32LE(22, 18);
  return Buffer.concat([head, image]);
}

function site(files: Record<string, Uint8Array | string>) {
  const calls: string[] = [];
  const fetchPage: typeof safeFetch = async (url) => {
    calls.push(url);
    const file = files[url];
    return file === undefined ? null : { url, contentType: "", body: new Uint8Array(Buffer.from(file)) };
  };
  return { calls, fetchPage };
}

function memoryCache(value?: string, age = 0) {
  const saved = new Map<string, string>();
  return {
    saved,
    get: async () => (value === undefined ? null : { value, fetchedAt: Date.now() - age }),
    set: async (key: string, icon: string) => void saved.set(key, icon),
  };
}

const base64 = (file: Buffer) => file.toString("base64");
const icon = (href: string, sizes = "") => `<link sizes="${sizes}" rel="shortcut icon" href="${href}">`;

test("prefers declared icons, smallest of 48 px or more", async () => {
  const { fetchPage } = site({
    "https://a.com/32.png": png(32),
    "https://a.com/menu/64.png?a=1&b=2": png(64),
    "https://cdn.b.com/96.png": png(96),
    "https://a.com/apple.png": png(50),
    "https://a.com/favicon.ico": png(48),
  });
  const html = icon("/32.png", "32x32") + icon("//cdn.b.com/96.png", "96x96") +
    icon("64.png?a=1&amp;b=2") + "<link rel=apple-touch-icon href=/apple.png>";
  const cache = memoryCache();
  assert.equal(await siteIcon(PAGE, html, cache, fetchPage), base64(png(64)));
  assert.deepEqual([...cache.saved], [["icon:a.com", base64(png(64))]]);
});

test("takes a sharper icon from a later group over a small declared one", async () => {
  const files = { "https://a.com/32.png": png(32), "https://a.com/favicon.ico": png(48) };
  assert.equal(await siteIcon(PAGE, icon("/32.png"), memoryCache(), site(files).fetchPage), base64(png(48)));
});

test("rejects unusable images and remembers that there is no icon", async () => {
  const unusable = {
    small: png(16),
    wide: png(64, 48),
    blank: png(48, 48, () => [255, 255, 255, 255]),
    transparent: png(48, 48, (x) => [x, 0, 0, 0]),
    cutShort: png(48).subarray(0, 60),
    tooHeavy: png(150, 150, () => Array.from({ length: 4 }, () => Math.floor(Math.random() * 256))),
    webPage: "<!doctype html><title>Not found</title>",
    badIco: Buffer.from([0, 0, 1, 0, 9, 0, 1, 1, 1]),
  };
  for (const [name, file] of Object.entries(unusable)) {
    const cache = memoryCache();
    const { fetchPage } = site({ "https://a.com/favicon.ico": file });
    assert.equal(await siteIcon(PAGE, "", cache, fetchPage), null, name);
    assert.equal(cache.saved.get("icon:a.com"), "none", name);
  }
});

test("converts an ICO bitmap to PNG", async () => {
  const { fetchPage } = site({ "https://a.com/favicon.ico": ico() });
  const result = Buffer.from((await siteIcon(PAGE, "", memoryCache(), fetchPage)) ?? "", "base64");
  assert.equal(result.readUInt32BE(16), 32);
  const pixels = inflateSync(result.subarray(41, 41 + result.readUInt32BE(33)));
  assert.deepEqual([...pixels.subarray(1, 9)], [0, 0, 255, 0, 0, 0, 255, 255]);
  assert.deepEqual([...pixels.subarray(31 * 129 + 1, 31 * 129 + 5)], [255, 0, 0, 255]);
});

test("reads the homepage when there is no html, and skips SVG and http icons", async () => {
  const { calls, fetchPage } = site({
    "https://a.com": icon("/logo.svg") + icon("http://a.com/x.png") + icon("/good.png"),
    "https://a.com/good.png": png(48),
  });
  assert.equal(await siteIcon(PAGE, null, memoryCache(), fetchPage), base64(png(48)));
  assert.equal(calls[0], "https://a.com");
  assert.ok(!calls.some((url) => url.endsWith(".svg") || url.startsWith("http:")));
});

test("has the USDA icon ready without a request", async () => {
  const { calls, fetchPage } = site({});
  const usda = await siteIcon("https://fdc.nal.usda.gov/food-details/1/nutrients", null, memoryCache(), fetchPage);
  assert.equal(Buffer.from(usda ?? "", "base64").readUInt32BE(16), 64);
  assert.deepEqual(calls, []);
});

test("keeps good icons 7 days and a missing one 1 day", async () => {
  for (const [value, age, expected, fetches] of [
    ["abc", 6.9 * DAY, "abc", false],
    ["abc", 7.1 * DAY, null, true],
    ["none", 0.9 * DAY, null, false],
    ["none", 1.1 * DAY, null, true],
  ] as const) {
    const { calls, fetchPage } = site({});
    assert.equal(await siteIcon(PAGE, "", memoryCache(value, age), fetchPage), expected);
    assert.equal(calls.length > 0, fetches);
  }
});

test("gives up after 2.5 seconds but still caches the late icon", async () => {
  const { fetchPage } = site({ "https://a.com/favicon.ico": png(48) });
  const slow: typeof safeFetch = async (...args) => {
    await new Promise((resolve) => setTimeout(resolve, 2600));
    return fetchPage(...args);
  };
  const cache = memoryCache();
  const started = performance.now();
  assert.equal(await siteIcon(PAGE, "", cache, slow), null);
  assert.ok(performance.now() - started < 2590);
  await new Promise((resolve) => setTimeout(resolve, 300));
  assert.equal(cache.saved.get("icon:a.com"), base64(png(48)));
});

test("never throws", async (t) => {
  t.mock.method(console, "warn", () => {});
  assert.equal(await siteIcon("not a url", "", memoryCache(), site({}).fetchPage), null);
});
