import assert from "node:assert/strict";
import { test } from "node:test";
import { clientIp, isWithinLimit } from "./usage-limit.ts";

const limiter = (reply: unknown) => {
  const calls: unknown[][] = [];
  const rpc = (...args: unknown[]) => {
    calls.push(args);
    return Promise.resolve(reply);
  };
  return { calls, rpc };
};

test("uses the address the platform sets", () => {
  const headers = new Headers({
    "cf-connecting-ip": "203.0.113.7",
    "x-forwarded-for": "198.51.100.1, 203.0.113.7",
  });
  assert.equal(clientIp(headers), "203.0.113.7");
});

test("falls back to the first forwarded address, then to unknown", () => {
  const headers = new Headers({ "x-forwarded-for": "198.51.100.1, 10.0.0.1" });
  assert.equal(clientIp(headers), "198.51.100.1");
  assert.equal(clientIp(new Headers()), "unknown");
});

test("records one precheck credit against the hashed address", async () => {
  const supabase = limiter({ data: [{ allowed: true }], error: null });
  assert.equal(await isWithinLimit(supabase, "abc"), true);
  assert.deepEqual(supabase.calls, [["check_and_record_usage", {
    p_user_id: null,
    p_ip_hash:
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    p_request_type: "precheck",
    p_cost_credits: 1,
  }]]);
});

test("is not within the limit when refused or when the limiter fails", async () => {
  const replies = [
    { data: [{ allowed: false, reason: "minute_limit" }], error: null },
    { data: null, error: { message: "down" } },
    { data: [], error: null },
  ];
  for (const reply of replies) {
    assert.equal(await isWithinLimit(limiter(reply), "abc"), false);
  }
  const throwing = { rpc: () => Promise.reject(new Error("down")) };
  assert.equal(await isWithinLimit(throwing, "abc"), false);
});
