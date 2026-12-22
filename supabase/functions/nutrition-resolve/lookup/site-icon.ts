import { safeFetch } from "./safe-fetch.ts";
import type { SiteCache } from "./site-cache.ts";

type Bytes = Uint8Array<ArrayBuffer>;

const TOTAL_MS = 800;
const REQUEST_MS = 2000;
const DAY_MS = 24 * 60 * 60 * 1000;
const NO_ICON = "none";
const MAX_RESULT_BYTES = 64 * 1024;
const PNG_SIGNATURE = [137, 80, 78, 71, 13, 10, 26, 10];

// FoodData Central's own favicon is only 16 px.
const USDA_HOST = "fdc.nal.usda.gov";
const USDA_ICON = "https://www.nal.usda.gov/themes/custom/nal_global/images/favicons/favicon-144.png";

const DEFAULT_ICON_HASHES = new Set([
  "3d10f7da6c603178340081668c4ac5b3ae9743ca9a262ab0fcd312fbb9f48bdd", // React
  "c386396ec70db3608075b5fbfaac4ab1ccaa86ba05a68ab393ec551eb66c3e00", // React 192 px
  "9ea4f4da7050c0cc408926f6a39c253624e9babb1d43c7977cd821445a60b461", // React 512 px
  "c28fdd2a4f31e2dc64f653962286da5c82a4cdfc518b242d32812c624e9a19a4", // Next.js
  "2b8ad2d33455a8f736fc3a8ebf8f0bdea8848ad4c0db48a2833bd0f9cd775932", // Next.js 12
  "fb0d8e4f156dd5614b7c8f3ef1b43e85b2cf181f8043e0fc597c405172e420e9", // WordPress
  "db50ba7610eeb42ee1fc2c5fab5796644b36256e958e8452a3958282b072f944", // WordPress, older
  "db74ab0b78338c1f778f8398c45f4103c99aea0e845a3118a7750b4eeafd3445", // Vue
  "1057b17aec08a7191d134000203947f195a8aa7c84c39f1164cee8d01279762a", // Nuxt
  "f9102be80297c0529207607be5277b4f90bca89d65988fa1771b91c7894e815f", // Angular
  "299a899d58416e84ead0d75af019bd1d6a7c12d931372e16b0d2fee5cfb74f7b", // Drupal
]);

export async function siteIcon(
  pageUrl: string,
  html: string | null,
  cache: SiteCache,
  fetchPage: typeof safeFetch = safeFetch,
): Promise<string | null> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  // A late icon still finishes into the cache for the next lookup.
  const late = new Promise<null>((resolve) => {
    timer = setTimeout(() => resolve(null), TOTAL_MS);
  });
  const icon = loadIcon(pageUrl, html, cache, fetchPage).catch((error) => {
    console.warn(`siteIcon failed: ${error instanceof Error ? error.name : "unknown"}`);
    return null;
  });
  const result = await Promise.race([icon, late]);
  clearTimeout(timer);
  return result;
}

async function loadIcon(
  pageUrl: string,
  html: string | null,
  cache: SiteCache,
  fetchPage: typeof safeFetch,
): Promise<string | null> {
  const { hostname, origin } = new URL(pageUrl);
  const key = `icon:${hostname}`;
  const cached = await cache.get(key);
  if (cached) {
    const maxAge = cached.value === NO_ICON ? DAY_MS : 7 * DAY_MS;
    if (Date.now() - cached.fetchedAt < maxAge) return cached.value === NO_ICON ? null : cached.value;
  }

  let urls = [[USDA_ICON]];
  if (hostname !== USDA_HOST) {
    let page = { url: pageUrl, html: html ?? "" };
    if (html === null) {
      const home = await fetchPage(origin, { maxBytes: 1.5e6, timeoutMs: REQUEST_MS, accept: "text/html" });
      if (home) page = { url: home.url, html: new TextDecoder().decode(home.body) };
    }
    urls = iconUrls(page.html, page.url);
  }

  const icon = await bestIcon(urls, fetchPage);
  const value = icon ? toBase64(icon) : NO_ICON;
  await cache.set(key, value);
  return icon && value;
}

/** Icon addresses in groups, the preferred group first. */
function iconUrls(html: string, pageUrl: string): string[][] {
  const baseTag = html.match(/<base\s[^<>]{1,2000}>/i)?.[0] ?? "";
  const base = parseUrl(attribute(baseTag, "href") ?? "", pageUrl)?.href ?? pageUrl;
  const declared: { url: string; size: number }[] = [];
  const apple: { url: string; size: number }[] = [];

  for (const [tag] of html.matchAll(/<link\s[^<>]{1,2000}>/gi)) {
    const rel = (attribute(tag, "rel") ?? "").toLowerCase().split(/\s+/);
    const url = parseUrl(attribute(tag, "href") ?? "", base);
    if (url?.protocol !== "https:" || url.pathname.endsWith(".svg")) continue;
    const link = { url: url.href, size: parseInt(attribute(tag, "sizes") ?? "") || 48 };
    if (rel.includes("icon")) declared.push(link);
    else if (rel.some((word) => word.startsWith("apple-touch-icon"))) apple.push(link);
  }
  if (apple.length === 0) apple.push({ url: new URL("/apple-touch-icon.png", pageUrl).href, size: 180 });

  const closest = (links: typeof declared, count: number) => [
    ...new Set(links.sort((a, b) => bySize(a.size, b.size)).map((link) => link.url)),
  ].slice(0, count);
  return [closest(declared, 3), closest(apple, 2), [new URL("/favicon.ico", pageUrl).href]];
}

/** Smallest of 48 px or more first, then the largest below. */
function bySize(a: number, b: number): number {
  return Number(a < 48) - Number(b < 48) || (a < 48 ? b - a : a - b);
}

function parseUrl(href: string, base: string): URL | null {
  return href && URL.canParse(href, base) ? new URL(href, base) : null;
}

function attribute(tag: string, name: string): string | null {
  const match = tag.match(new RegExp(`\\s${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)'|([^\\s>]+))`, "i"));
  return match && (match[1] ?? match[2] ?? match[3]).trim().replaceAll("&amp;", "&");
}

async function bestIcon(groups: string[][], fetchPage: typeof safeFetch): Promise<Bytes | null> {
  // Reversed so that a repeated address keeps its preferred group.
  const groupOf = new Map(
    groups.flatMap((urls, group) => urls.map((url) => [url, group] as const)).reverse(),
  );
  const found = await Promise.all(
    Array.from(groupOf, async ([url, group]) => {
      const file = await fetchPage(url, {
        maxBytes: 256 * 1024,
        timeoutMs: REQUEST_MS,
        accept: "image/png, image/x-icon",
      });
      const png = file && (await readIcon(new Uint8Array(file.body)).catch(() => null));
      return png ? [{ png, group, width: viewOf(png).getUint32(16) }] : [];
    }),
  );
  const [best] = found.flat().sort((a, b) =>
    Number(a.width < 48) - Number(b.width < 48) || a.group - b.group || bySize(a.width, b.width)
  );
  return best?.png ?? null;
}

async function readIcon(file: Bytes): Promise<Bytes | null> {
  const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", file));
  if (DEFAULT_ICON_HASHES.has(Array.from(hash, (byte) => byte.toString(16).padStart(2, "0")).join(""))) {
    return null;
  }
  const png = isPng(file) ? file : await icoToPng(file);
  if (!png || png.length > MAX_RESULT_BYTES) return null;
  const width = viewOf(png).getUint32(16);
  const height = viewOf(png).getUint32(20);
  if (width !== height || width < 32 || width > 1024) return null;
  return (await isBlank(png, width, height)) ? null : png;
}

function viewOf(bytes: Bytes): DataView {
  return new DataView(bytes.buffer, bytes.byteOffset, bytes.length);
}

function isPng(bytes: Bytes): boolean {
  return PNG_SIGNATURE.every((byte, i) => bytes[i] === byte);
}

/** True when every pixel is the same or transparent. Throws on a damaged file. */
async function isBlank(png: Bytes, width: number, height: number): Promise<boolean> {
  const [depth, color, , , interlaced] = png.subarray(24, 29);
  const channels = [1, 0, 3, 1, 2, 0, 4][color];
  const data: Bytes[] = [];
  const view = viewOf(png);
  for (let at = 8; at + 12 <= png.length; at += view.getUint32(at) + 12) {
    if (view.getUint32(at + 4) === 0x49444154) data.push(png.subarray(at + 8, at + 8 + view.getUint32(at)));
  }

  const pixel = Math.max(1, (channels * depth) / 8);
  const stride = Math.ceil((width * channels * depth) / 8);
  const raw = await inflate(data, height * (stride + 1));
  if (interlaced) return false;

  let above = new Uint8Array(stride);
  let first: Uint8Array | undefined;
  let uniform = true;
  let transparent = color === 4 || color === 6;
  for (let y = 0; y < height; y++) {
    const filter = raw[y * (stride + 1)];
    const row = raw.slice(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    for (let x = 0; x < stride; x++) {
      const left = x < pixel ? 0 : row[x - pixel];
      const corner = x < pixel ? 0 : above[x - pixel];
      row[x] += [0, left, above[x], (left + above[x]) >> 1, paeth(left, above[x], corner)][filter];
      first ??= row;
      if (row[x] !== first[x % pixel]) uniform = false;
      if (x % pixel >= pixel - depth / 8 && row[x]) transparent = false;
    }
    if (!uniform && !transparent) return false;
    above = row;
  }
  return true;
}

function paeth(left: number, up: number, corner: number): number {
  const toLeft = Math.abs(up - corner);
  const toUp = Math.abs(left - corner);
  const toCorner = Math.abs(left + up - 2 * corner);
  if (toLeft <= toUp && toLeft <= toCorner) return left;
  return toUp <= toCorner ? up : corner;
}

/** Reads exactly `size` bytes, so a small file cannot expand without limit. */
async function inflate(data: Bytes[], size: number): Promise<Bytes> {
  const out = new Uint8Array(size);
  let filled = 0;
  for await (const chunk of new Blob(data).stream().pipeThrough(new DecompressionStream("deflate"))) {
    out.set(chunk.subarray(0, size - filled), filled);
    filled += chunk.length;
    if (filled >= size) return out;
  }
  throw new Error("image data too short");
}

async function icoToPng(ico: Bytes): Promise<Bytes | null> {
  const view = viewOf(ico);
  if (view.getUint32(0) !== 0x00000100) return null;
  const entries = Array.from({ length: view.getUint16(4, true) }, (_, i) => {
    const at = 6 + 16 * i;
    const start = view.getUint32(at + 12, true);
    return {
      width: ico[at] || 256,
      depth: view.getUint16(at + 6, true),
      image: ico.subarray(start, start + view.getUint32(at + 8, true)),
    };
  });
  const [{ image }] = entries.sort((a, b) => bySize(a.width, b.width) || b.depth - a.depth);
  return isPng(image) ? image : bitmapToPng(image);
}

async function bitmapToPng(bitmap: Bytes): Promise<Bytes | null> {
  const view = viewOf(bitmap);
  const headerSize = view.getUint32(0, true);
  const width = view.getInt32(4, true);
  const height = view.getInt32(8, true) / 2;
  const depth = view.getUint16(14, true);
  const compressed = view.getUint32(16, true) !== 0;
  if (width !== height || width < 32 || width > 256 || compressed || ![1, 4, 8, 24, 32].includes(depth)) {
    return null;
  }

  const colors = depth <= 8 ? view.getUint32(32, true) || 1 << depth : 0;
  const pixels = headerSize + colors * 4;
  const stride = Math.ceil((width * depth) / 32) * 4;
  const maskStride = Math.ceil(width / 32) * 4;
  const mask = pixels + stride * height;
  if (bitmap.length < mask) return null;
  const hasAlpha = depth === 32 &&
    bitmap.subarray(pixels, mask).some((byte, i) => i % 4 === 3 && byte > 0);

  const raw = new Uint8Array(height * (width * 4 + 1));
  for (let y = 0; y < height; y++) {
    const row = height - 1 - y;
    for (let x = 0; x < width; x++) {
      let from = pixels + row * stride + (x * depth) / 8;
      if (depth <= 8) {
        const index = (bitmap[Math.floor(from)] >> (8 - depth - ((x * depth) & 7))) & ((1 << depth) - 1);
        from = headerSize + index * 4;
      }
      const masked = (bitmap[mask + row * maskStride + (x >> 3)] >> (7 - (x & 7))) & 1;
      const alpha = hasAlpha ? bitmap[from + 3] : masked ? 0 : 255;
      raw.set([bitmap[from + 2], bitmap[from + 1], bitmap[from], alpha], y * (width * 4 + 1) + 1 + x * 4);
    }
  }
  return encodePng(width, height, raw);
}

async function encodePng(width: number, height: number, raw: Bytes): Promise<Bytes> {
  const header = new Uint8Array(13);
  viewOf(header).setUint32(0, width);
  viewOf(header).setUint32(4, height);
  header.set([8, 6], 8);
  const deflated = new Blob([raw]).stream().pipeThrough(new CompressionStream("deflate"));
  const data = new Uint8Array(await new Response(deflated).arrayBuffer());
  const parts = [
    new Uint8Array(PNG_SIGNATURE),
    pngChunk("IHDR", header),
    pngChunk("IDAT", data),
    pngChunk("IEND", new Uint8Array()),
  ];
  return new Uint8Array(await new Blob(parts).arrayBuffer());
}

function pngChunk(type: string, data: Bytes): Bytes {
  const chunk = new Uint8Array(data.length + 12);
  chunk.set(new TextEncoder().encode(type), 4);
  chunk.set(data, 8);
  viewOf(chunk).setUint32(0, data.length);
  viewOf(chunk).setUint32(data.length + 8, crc32(chunk.subarray(4, data.length + 8)));
  return chunk;
}

function crc32(bytes: Bytes): number {
  let crc = ~0;
  for (const byte of bytes) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) crc = crc & 1 ? (crc >>> 1) ^ 0xedb88320 : crc >>> 1;
  }
  return ~crc >>> 0;
}

function toBase64(bytes: Bytes): string {
  return btoa(Array.from(bytes, (byte) => String.fromCharCode(byte)).join(""));
}
