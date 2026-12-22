import assert from "node:assert/strict";
import { test } from "node:test";
import { siteCache } from "./site-cache.ts";

test("reads and writes rows by key", async () => {
  const rows = new Map<string, { value: string; fetched_at: string }>();
  const cache = siteCache({
    from: (table) => {
      assert.equal(table, "lookup_site_cache");
      return {
        select: () => ({
          eq: (_column: string, key: string) => ({
            maybeSingle: async () => ({ data: rows.get(key) ?? null, error: null }),
          }),
        }),
        upsert: async ({ key, ...row }: { key: string; value: string; fetched_at: string }) => {
          rows.set(key, row);
          return { error: null };
        },
      };
    },
  });
  assert.equal(await cache.get("icon:a.com"), null);
  await cache.set("icon:a.com", "x");
  const found = await cache.get("icon:a.com");
  assert.equal(found?.value, "x");
  assert.ok(Math.abs(Date.now() - found.fetchedAt) < 1000);
});

test("survives a failing database", async (t) => {
  t.mock.method(console, "warn", () => {});
  const failed = async () => ({ data: null, error: new Error("down") });
  const returnsError = siteCache({
    from: () => ({ select: () => ({ eq: () => ({ maybeSingle: failed }) }), upsert: failed }),
  });
  const throws = siteCache({
    from: () => {
      throw new Error("down");
    },
  });
  for (const cache of [returnsError, throws]) {
    assert.equal(await cache.get("icon:a.com"), null);
    await cache.set("icon:a.com", "x");
  }
});
