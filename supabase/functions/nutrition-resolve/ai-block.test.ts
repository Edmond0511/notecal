import assert from "node:assert/strict";
import { test } from "node:test";
import { checkAiBlock } from "./ai-block.ts";

const database = (result: { data: unknown; error: unknown }) => ({
  from: (table: string) => ({
    select: () => ({
      eq: (column: string, value: string) => ({
        maybeSingle: () => {
          assert.deepEqual([table, column, value], ["ai_blocks", "user_id", "user-1"]);
          return Promise.resolve(result);
        },
      }),
    }),
  }),
});

test("lets a user through when they are not blocked", async () => {
  assert.equal(await checkAiBlock(database({ data: null, error: null }), "user-1", {}), null);
});

test("answers a blocked user with the daily limit that released apps understand", async () => {
  const response = await checkAiBlock(
    database({ data: { user_id: "user-1" }, error: null }),
    "user-1",
    {},
  );
  assert.equal(response?.status, 429);
  assert.deepEqual(await response?.json(), {
    error: "rate_limit_exceeded",
    reason: "day_limit",
    retryAfterSeconds: 3600,
  });
});

test("refuses AI when the block list cannot be read", async () => {
  const response = await checkAiBlock(
    database({ data: null, error: { message: "down" } }),
    "user-1",
    {},
  );
  assert.equal(response?.status, 503);
});
