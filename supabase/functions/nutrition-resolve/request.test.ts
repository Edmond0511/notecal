import assert from "node:assert/strict";
import { test } from "node:test";
import { parseRequest, readBody } from "./request.ts";

const macros = { kcal: 208.5, protein: 20, fat: 13, carbs: 0 };
const fields = { foodText: "Salmon", currentMacros: macros, qty: 150, unit: "g", userFeedback: "It was 200 g" };
const correction = { correctionMode: true, ...fields };

function accepts(body: unknown, request: unknown) {
  assert.deepEqual(parseRequest(body), { ok: true, request });
}

function rejects(body: unknown, status: number, error: string) {
  assert.deepEqual(parseRequest(body), { ok: false, status, error });
}

test("accepts text from the Expo and Swift apps, and a stream from Swift", () => {
  accepts({ foodText: "2 eggs" }, { mode: "text", foodText: "2 eggs", stream: false });
  accepts({ textLine: " 2 eggs " }, { mode: "text", foodText: "2 eggs", stream: false });
  accepts({ foodText: "2 eggs", stream: true }, { mode: "text", foodText: "2 eggs", stream: true });
});

test("accepts photos from the Expo and Swift apps", () => {
  const photo = { photoMode: true, base64Image: "aGk=", mimeType: "image/jpeg" };
  const request = { mode: "photo", base64Image: "aGk=", mimeType: "image/jpeg" };
  accepts(photo, { ...request, lookup: false });
  accepts({ ...photo, lookup: true }, { ...request, lookup: true });
  accepts({ ...photo, mimeType: null }, { ...request, lookup: false });
});

test("accepts corrections from the Expo and Swift apps", () => {
  accepts(correction, { mode: "correction", ...fields });
  const all = { ...macros, fiber: 1, sugar: 2, sodium: 59, potassium: 363, water: 90 };
  accepts({ ...correction, qty: 187.5, currentMacros: all }, { mode: "correction", ...fields, qty: 187.5, currentMacros: all });
});

test("treats null like a missing field", () => {
  const nulls = { textLine: null, userFeedback: null, base64Image: null, mimeType: null, unit: null, qty: null };
  const flags = { currentMacros: null, correctionMode: null, photoMode: null, stream: null, lookup: null };
  accepts({ ...nulls, ...flags, foodText: "2 eggs" }, { mode: "text", foodText: "2 eggs", stream: false });
  accepts({ ...correction, qty: null, unit: null, currentMacros: { ...macros, fiber: null } }, {
    mode: "correction", ...fields, qty: undefined, unit: undefined,
  });
});

test("caps every string at its limit", () => {
  const caps: [string, number, string][] = [
    ["textLine", 500, "textLine too long"],
    ["foodText", 500, "foodText too long"],
    ["userFeedback", 1000, "userFeedback too long"],
    ["base64Image", 8_000_000, "base64Image too large"],
    ["unit", 50, "unit too long"],
  ];
  for (const [field, max, error] of caps) {
    assert.equal(parseRequest({ ...correction, [field]: "a".repeat(max) }).ok, true, field);
    rejects({ ...correction, [field]: "a".repeat(max + 1) }, 413, error);
  }
});

test("rejects the wrong type for every field", () => {
  for (const field of ["textLine", "foodText", "userFeedback", "base64Image", "mimeType", "unit"]) {
    for (const value of [1, true, ["a"], { a: 1 }]) rejects({ ...correction, [field]: value }, 400, "invalid_request");
  }
  for (const field of ["correctionMode", "photoMode", "stream", "lookup"]) {
    for (const value of [1, "true", [], {}]) rejects({ ...correction, [field]: value }, 400, "invalid_request");
  }
  for (const value of ["150", true, [1], -1, 50_001, NaN, Infinity]) {
    rejects({ ...correction, qty: value }, 400, "invalid_request");
  }
  for (const value of ["a", 1, true, [macros]]) rejects({ ...correction, currentMacros: value }, 400, "invalid_request");
  for (const body of [null, "a", 1, []]) rejects(body, 400, "invalid_request");
});

test("keeps only known macros within their ranges", () => {
  const result = parseRequest({ ...correction, currentMacros: { ...macros, note: "a", extra: 1 } });
  assert.ok(result.ok && result.request.mode === "correction");
  assert.deepEqual(result.request.currentMacros, macros);

  const limits = {
    kcal: 20_000, protein: 2000, fat: 2000, carbs: 2000, fiber: 2000,
    sugar: 2000, sodium: 100_000, potassium: 100_000, water: 20_000,
  };
  assert.equal(parseRequest({ ...correction, currentMacros: limits }).ok, true);
  for (const [key, max] of Object.entries(limits)) {
    for (const value of [max + 1, -1, "1", true, {}, Infinity]) {
      rejects({ ...correction, currentMacros: { ...macros, [key]: value } }, 400, "invalid_request");
    }
  }
});

test("keeps the existing errors for incomplete requests", () => {
  for (const field of ["foodText", "currentMacros", "userFeedback"]) {
    rejects({ ...correction, [field]: undefined }, 400, "Missing required fields for correction");
  }
  rejects({}, 400, "Food text is required");
  rejects({ foodText: "  " }, 400, "Food text is required");
  rejects({ photoMode: true, base64Image: "aGk=", mimeType: "image/gif" }, 400, "unsupported_image_mime_type");
});

test("limits the bytes read from the body", async () => {
  // The é is split across two chunks.
  const bytes = new TextEncoder().encode("café");
  const body = () => ReadableStream.from([bytes.slice(0, 4), bytes.slice(4)]) as ReadableStream<Uint8Array>;
  assert.equal(await readBody(body(), 5), "café");
  assert.equal(await readBody(body(), 4), null);
  assert.equal(await readBody(null), "");
});
