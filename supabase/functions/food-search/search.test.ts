import assert from "node:assert/strict";
import { test } from "node:test";
import { parseRequest } from "./search.ts";

const invalid = (error: string) => ({ mode: "invalid", error });

test("uses 15 results per list when no limit is sent", () => {
  assert.deepEqual(parseRequest({ query: " apple\n" }), { mode: "search", query: "apple", limit: 15 });
  assert.deepEqual(parseRequest({ query: "apple", limit: null }), { mode: "search", query: "apple", limit: 15 });
});

test("clamps whole limits to 1 through 50", () => {
  for (const [limit, expected] of [[0, 1], [-5, 1], [1, 1], [20, 20], [50, 50], [51, 50], [1e15, 50]]) {
    assert.deepEqual(parseRequest({ query: "apple", limit }), { mode: "search", query: "apple", limit: expected });
  }
});

test("rejects limits that are not whole numbers", () => {
  for (const limit of [1.5, "15", true, [15], {}, NaN, Infinity]) {
    assert.deepEqual(parseRequest({ query: "apple", limit }), invalid("invalid_request"));
  }
});

test("rejects bodies and queries of the wrong type", () => {
  for (const body of [null, undefined, "apple", 5, { query: 12 }, { query: ["apple"] }, { query: { length: 5 } }]) {
    assert.deepEqual(parseRequest(body), invalid("invalid_request"));
  }
});

test("keeps the replies for short and long queries", () => {
  for (const query of [undefined, "", " a "]) {
    assert.deepEqual(parseRequest({ query }), invalid("Query must be at least 2 characters"));
  }
  assert.equal(parseRequest({ query: "a".repeat(100) }).mode, "search");
  assert.deepEqual(parseRequest({ query: "a".repeat(101) }), invalid("Query too long (max 100 chars)"));
});

test("accepts only numeric food ids", () => {
  assert.deepEqual(parseRequest({ mode: "detail", foodId: "33691" }), { mode: "detail", foodId: "33691" });
  for (const foodId of [33691, ["33691"], {}, "abc", "12a", " 12", "12\n", "-1", "1.5", "007", "1".repeat(20)]) {
    assert.deepEqual(parseRequest({ mode: "detail", foodId }), invalid("Invalid foodId"));
  }
});

test("searches unless detail mode comes with a food id", () => {
  assert.equal(parseRequest({ query: "apple", mode: "detail" }).mode, "search");
  assert.equal(parseRequest({ query: "apple", mode: "other", foodId: "7" }).mode, "search");
});
