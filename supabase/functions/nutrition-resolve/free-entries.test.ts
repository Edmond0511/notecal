import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { beforeEach, test } from "node:test";

// index.ts imports these by URL, which node cannot load.
const REMOTE: Record<string, string> = {
  "https://deno.land/std@0.168.0/http/server.ts": "export const serve = (handler) => { globalThis.handler = handler; };",
  "https://esm.sh/@supabase/supabase-js@2": "export const createClient = () => globalThis.database;",
  "https://esm.sh/zod@3": `
    const schema = new Proxy(() => schema, {
      get: (_, key) => key === "safeParse" ? (data) => ({ success: true, data }) : schema,
    });
    export const z = schema;`,
};
registerHooks({
  resolve: (specifier, context, next) =>
    specifier in REMOTE
      ? { url: `data:text/javascript,${encodeURIComponent(REMOTE[specifier])}`, shortCircuit: true }
      : next(specifier, context),
});

const MACROS = { kcal: 100, protein: 1, fat: 1, carbs: 1 };
const FOODS = { foods: [{ name: "water", kind: "water", amount: "1 cup", grams: 240, count: 1, confidence: 0.9, macros: { water: 240 } }] };
const ITEMS = { items: [{ label: "apple", confidence: 0.9, macros: MACROS }], totals: MACROS };
const ALLOWED = { allowed: true, reason: null, used: 4, entry_limit: 10, claim_day: "2027-01-02" };
const COUNT = { used: 4, limit: 10 };
const TYPED = { textLine: "apple" };
const STREAMED = { textLine: "water", stream: true };
const PHOTO = { photoMode: true, base64Image: "aGk=" };
const CORRECTION = { correctionMode: true, foodText: "apple", currentMacros: MACROS, userFeedback: "it was 200g", qty: 100, unit: "g" };

let calls: { name: string; args: any }[] = [];
let rpc: Record<string, { data: unknown; error: unknown }> = {};
let gemini: () => Promise<unknown>;
let background: Promise<unknown>[] = [];
let timeouts: number[] = [];
let obeysSignal = true;
let refundGate: Promise<unknown>;

// 100 times faster, so the real limits can run out in a test.
AbortSignal.timeout = (ms) => {
  timeouts.push(ms);
  const controller = new AbortController();
  setTimeout(() => controller.abort(new DOMException("out of time", "TimeoutError")), ms / 100);
  return controller.signal;
};

const query: any = new Proxy({}, {
  get: (_, key) =>
    key === "then" ? (done: (result: unknown) => void) => done({ data: null, error: null }) : () => query,
});
Object.assign(globalThis, {
  Deno: { env: { get: (name: string) => name === "GEMINI_API_KEY" ? "key" : undefined } },
  EdgeRuntime: { waitUntil: (work: Promise<unknown>) => background.push(work) },
  database: {
    auth: { getUser: () => Promise.resolve({ data: { user: { id: "user-1" } }, error: null }) },
    from: () => query,
    rpc: async (name: string, args: unknown) => {
      calls.push({ name, args });
      if (name === "refund_free_entry") await refundGate;
      return rpc[name];
    },
  },
  fetch: async (_: string, { signal }: { signal: AbortSignal }) => {
    const aborted = new Promise((_, reject) => {
      signal.addEventListener("abort", () => obeysSignal && reject(signal.reason));
    });
    const reply = await Promise.race([gemini(), aborted]);
    return Response.json({ candidates: [{ content: { parts: [{ text: JSON.stringify(reply) }] } }] });
  },
});
for (const method of ["log", "warn", "error"] as const) console[method] = () => {};
await import("./index.ts");

beforeEach(() => {
  calls = [];
  background = [];
  timeouts = [];
  obeysSignal = true;
  refundGate = Promise.resolve();
  gemini = () => Promise.reject(new Error("down"));
  rpc = {
    has_active_entitlement: { data: false, error: null },
    claim_free_entry: { data: [ALLOWED], error: null },
    check_and_record_usage: { data: [{ allowed: true, pending_row_id: 1 }], error: null },
    refund_free_entry: { data: 3, error: null },
  };
});

const request = (body: unknown): Promise<Response> =>
  (globalThis as any).handler(
    new Request("https://edge.test", {
      method: "POST",
      headers: { authorization: "Bearer token" },
      body: JSON.stringify(body),
    }),
  );

const named = (name: string) => calls.filter((call) => call.name === name);

async function answer(body: unknown): Promise<any> {
  const response = await request(body);
  const text = await response.text();
  await Promise.all(background);
  return JSON.parse(text.match(/event: result\ndata: (.*)/)?.[1] ?? text);
}

const successes: [string, unknown, unknown][] = [
  ["typed", TYPED, ITEMS],
  ["streamed", STREAMED, FOODS],
  ["photo", PHOTO, ITEMS],
  ["correction", CORRECTION, { ...FOODS, change: "amount", newAmount: 200 }],
];
for (const [name, body, reply] of successes) {
  test(`${name}: a success keeps the claim and returns the count`, async () => {
    gemini = () => Promise.resolve(reply);
    const result = await answer(body);
    assert.equal(result.error, undefined);
    assert.deepEqual(result.freeEntries, COUNT);
    assert.equal(named("claim_free_entry").length, 1);
    assert.equal(named("refund_free_entry").length, 0);
  });

  test(`${name}: Pro never touches the free count`, async () => {
    rpc.has_active_entitlement.data = true;
    gemini = () => Promise.resolve(reply);
    const result = await answer(body);
    assert.equal(result.error, undefined);
    assert.equal("freeEntries" in result, false);
    assert.deepEqual(calls.map((call) => call.name), ["has_active_entitlement", "check_and_record_usage"]);
  });

  test(`${name}: an AI failure refunds once`, async () => {
    const result = await answer(body);
    assert.ok(result.error);
    assert.equal("freeEntries" in result, false);
    assert.deepEqual(named("refund_free_entry").map((call) => call.args), [
      { p_user_id: "user-1", p_day: "2027-01-02" },
    ]);
  });

  test(`${name}: a rate limited request refunds once`, async () => {
    rpc.check_and_record_usage.data = [{ allowed: false, reason: "minute_limit" }];
    assert.equal((await answer(body)).reason, "minute_limit");
    assert.equal(named("refund_free_entry").length, 1);
  });
}

for (const [lookup, reply] of [
  [false, { not_food: true }],
  [false, { items: [] }],
  [true, { foods: [{ kind: "none" }] }],
] as const) {
  test(`a photo answered with ${JSON.stringify(reply)} refunds once`, async () => {
    gemini = () => Promise.resolve(reply);
    assert.equal((await answer({ ...PHOTO, lookup })).error, "not_food");
    assert.equal(named("refund_free_entry").length, 1);
  });
}

const NOTHING = { kcal: 0, protein: 0, fat: 0, carbs: 0 };
const UNRATED_EGGS = { items: [{ label: "eggs", confidence: 0, macros: MACROS }], totals: MACROS };
const typedItems = (...confidences: number[]) => ({
  items: confidences.map((confidence) => ({ label: "x", confidence, macros: NOTHING })),
  totals: NOTHING,
});
const useful: [string, unknown, unknown, boolean][] = [
  ["a correction that needs more detail", CORRECTION, { change: "unclear" }, false],
  ["a typed line that is not food", TYPED, typedItems(0), false],
  ["a streamed line that is not food", STREAMED, { foods: [{ kind: "none" }] }, false],
  ["typed water with 0 calories", TYPED, typedItems(0.95), true],
  ["streamed water with 0 calories", STREAMED, FOODS, true],
  ["typed food with its confidence set to 0", TYPED, UNRATED_EGGS, true],
  ["photographed water with 0 calories", PHOTO, typedItems(0.95), true],
  ["a typed line that is partly food", TYPED, typedItems(0, 0.9), true],
];
for (const [name, body, reply, counts] of useful) {
  test(`${name} ${counts ? "counts" : "refunds once"}`, async () => {
    gemini = () => Promise.resolve(reply);
    const result = await answer(body);
    assert.equal(result.error, undefined);
    assert.deepEqual(result.freeEntries, counts ? COUNT : undefined);
    assert.equal(named("refund_free_entry").length, counts ? 0 : 1);
  });
}

for (const [name, body] of [["typed", TYPED], ["streamed", STREAMED], ["photo", PHOTO]] as const) {
  test(`${name}: an AI call that never answers runs out of time and refunds once`, async () => {
    gemini = () => new Promise(() => {});
    assert.ok((await answer(body)).error);
    assert.equal(named("refund_free_entry").length, 1);
  });
}

test("a photo gets one budget, and the fallback only what is left of it", async () => {
  gemini = () => new Promise(() => {});
  assert.ok((await answer({ ...PHOTO, lookup: true })).error);
  const [budget, split, ...others] = timeouts;
  assert.ok(budget > 11_000 && budget <= 12_000);
  assert.equal(split, 8000);
  assert.deepEqual(others, []);
  assert.equal(named("refund_free_entry").length, 1);
});

test("a photo answer that arrives after the budget does not count", async () => {
  obeysSignal = false;
  gemini = () => new Promise((resolve) => setTimeout(resolve, 200, ITEMS));
  assert.ok((await answer(PHOTO)).error);
  await new Promise((resolve) => setTimeout(resolve, 120));
  assert.equal(named("refund_free_entry").length, 1);
});

for (const [name, reply] of [["an AI failure", null], ["text that is not food", { foods: [{ kind: "none" }] }]] as const) {
  test(`streamed: ${name} is refunded before the last event`, async () => {
    const order: string[] = [];
    refundGate = new Promise((resolve) => setTimeout(resolve, 30)).then(() => order.push("refunded"));
    if (reply) gemini = () => Promise.resolve(reply);
    const decoder = new TextDecoder();
    for await (const chunk of (await request(STREAMED)).body!) {
      if (decoder.decode(chunk).includes("event: result")) order.push("result");
    }
    assert.deepEqual(order, ["refunded", "result"]);
    assert.equal(named("refund_free_entry").length, 1);
  });
}

for (const [name, body] of [["typed", TYPED], ["streamed", STREAMED]] as const) {
  test(`${name}: a refund that hangs does not hold the answer back`, async () => {
    refundGate = new Promise(() => {});
    const start = Date.now();
    assert.match(await (await request(body)).text(), /AI service unavailable/);
    assert.ok(Date.now() - start < 2000);
  });
}

test("a client that leaves mid-stream gets its entry back", async () => {
  const { promise, resolve: reply } = Promise.withResolvers<unknown>();
  gemini = () => promise;
  const response = await request(STREAMED);
  await response.body?.cancel();
  assert.equal(named("refund_free_entry").length, 0);
  reply(FOODS);
  await Promise.all(background);
  assert.equal(named("refund_free_entry").length, 1);
});

test("a user with no entries left is asked for Pro", async () => {
  rpc.claim_free_entry.data = [{ ...ALLOWED, allowed: false, reason: "limit_reached", used: 10 }];
  const response = await request(TYPED);
  assert.equal(response.status, 403);
  assert.deepEqual(await response.json(), {
    error: "entitlement_required",
    reason: "free_entries_used",
    freeEntries: { used: 10, limit: 10 },
  });
  assert.deepEqual(calls.map((call) => call.name), ["has_active_entitlement", "claim_free_entry"]);
});

test("an empty pool answers with the daily limit that released apps understand", async () => {
  rpc.claim_free_entry.data = [{ ...ALLOWED, allowed: false, reason: "pool_empty" }];
  const response = await request(TYPED);
  assert.equal(response.status, 429);
  assert.equal(response.headers.get("Retry-After"), "300");
  assert.deepEqual(await response.json(), {
    error: "rate_limit_exceeded",
    reason: "day_limit",
    retryAfterSeconds: 300,
    freeEntries: COUNT,
  });
  assert.equal(named("refund_free_entry").length, 0);
});

for (const name of ["has_active_entitlement", "claim_free_entry"]) {
  test(`refuses AI when ${name} fails`, async () => {
    rpc[name] = { data: null, error: { message: "down" } };
    assert.equal((await request(TYPED)).status, 503);
    assert.equal(named("check_and_record_usage").length, 0);
  });
}
