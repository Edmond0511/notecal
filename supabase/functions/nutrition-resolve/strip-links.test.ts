import assert from "node:assert/strict";
import { test } from "node:test";
import { stripLinks } from "./strip-links.ts";

test("keeps the name of a markdown link", () => {
  assert.equal(
    stripLinks("Based on [McDonald's](https://www.mcdonalds.com/nutrition). 590 kcal."),
    "Based on McDonald's. 590 kcal.",
  );
});

test("handles parentheses inside a link", () => {
  assert.equal(
    stripLinks("[USDA](https://fdc.nal.usda.gov/food-search?query=pie&type=Survey%20(FNDDS)), scaled"),
    "USDA, scaled",
  );
});

test("removes bare links", () => {
  assert.equal(stripLinks("USDA (https://fdc.nal.usda.gov/food/1)"), "USDA");
  assert.equal(stripLinks("USDA https://fdc.nal.usda.gov"), "USDA");
});

test("leaves other text alone", () => {
  assert.equal(stripLinks("AI estimate (typical values) [raw]"), "AI estimate (typical values) [raw]");
});
