import assert from "node:assert/strict";
import { test } from "node:test";
import { errorCode, errorDetail } from "./error-code.ts";
import { askGemini } from "./lookup/gemini.ts";

const config = {
  apiKey: "test-key",
  models: { primary: "a", fallback: "b" },
  isRateLimited: async () => false,
  setRateLimited: async () => {},
};

function ask(fetchFn: typeof fetch) {
  return askGemini(config, "system", "2 eggs", 1000, undefined, fetchFn);
}

test("maps each known failure to a code", () => {
  const codes: [string, string][] = [
    ["GEMINI_API_KEY_NOT_CONFIGURED", "ai_not_configured"],
    ["All Gemini models unavailable", "ai_unavailable"],
    ["Gemini API error: 400", "ai_request_failed"],
    ["Gemini returned no candidates: SAFETY", "ai_bad_response"],
    ["Gemini returned no foods", "ai_bad_response"],
    ["Gemini returned a malformed amount", "ai_bad_response"],
    ["Gemini returned malformed nutrition data", "ai_bad_response"],
    ["Gemini response missing text content", "ai_bad_response"],
    ["No JSON found in Gemini response", "ai_bad_response"],
    ["Failed to parse Gemini response", "ai_bad_response"],
  ];
  for (const [message, code] of codes) assert.equal(errorCode(new Error(message)), code, message);
  assert.equal(errorCode(new DOMException("signal timed out", "TimeoutError")), "ai_timeout");
  assert.equal(errorCode(new SyntaxError("Unexpected token")), "ai_bad_response");
});

test("maps what askGemini throws", async () => {
  const failures: [() => Response, string][] = [
    [() => new Response("", { status: 429 }), "ai_unavailable"],
    [() => new Response("", { status: 503 }), "ai_unavailable"],
    [() => new Response("", { status: 400 }), "ai_request_failed"],
    [() => Response.json({ candidates: [] }), "ai_bad_response"],
    [() => new Response("<html>"), "ai_bad_response"],
  ];
  for (const [respond, code] of failures) {
    await assert.rejects(ask(async () => respond()), (error) => errorCode(error) === code, code);
  }
});

test("sends the key in a header and not in the URL", async () => {
  await ask(async (url, init) => {
    assert.ok(!String(url).includes("test-key"));
    assert.equal(new Headers(init?.headers).get("x-goog-api-key"), "test-key");
    return Response.json({ candidates: [{ content: { parts: [{ text: "{}" }] } }] });
  });
});

test("never repeats the text of an unknown error", () => {
  const text = "error sending request for url (https://example.com/v1/models/a:generateContent?key=test-key)";
  for (const error of [new TypeError(text), new Error(text), text, null, undefined, { message: text }]) {
    assert.equal(errorCode(error), "internal_error");
  }
  assert.equal(errorDetail(new TypeError(text)), "TypeError");
  assert.equal(errorDetail(new SyntaxError('Unexpected token, "2 eggs"')), "SyntaxError");
  assert.equal(errorDetail(text), "unknown error");
});

test("keeps the text of our own errors for the logs", () => {
  assert.equal(errorDetail(new Error("Gemini API error: 400")), "Gemini API error: 400");
});
