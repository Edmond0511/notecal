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
let queries: { table: string; method: string; args: any[] }[] = [];
let cacheReply: (method: string) => unknown;

// 100 times faster, so the real limits can run out in a test.
AbortSignal.timeout = (ms) => {
  timeouts.push(ms);
  const controller = new AbortController();
  setTimeout(() => controller.abort(new DOMException("out of time", "TimeoutError")), ms / 100);
  return controller.signal;
};

const CACHE = "lookup_answer_cache";
const EMPTY = { data: null, error: null };
const ICON = { data: { value: "https://icon.test", fetched_at: new Date().toISOString() }, error: null };
const from = (table: string, first?: string): any =>
  new Proxy({}, {
    get: (_, method: string) => {
      if (method === "then") {
        const reply = Promise.resolve(table === CACHE ? cacheReply(first!) : table === "lookup_site_cache" ? ICON : EMPTY);
        return reply.then.bind(reply);
      }
      return (...args: unknown[]) => {
        queries.push({ table, method, args });
        return from(table, first ?? method);
      };
    },
  });
Object.assign(globalThis, {
  Deno: { env: { get: (name: string) => name === "GEMINI_API_KEY" ? "key" : undefined } },
  EdgeRuntime: { waitUntil: (work: Promise<unknown>) => background.push(work) },
  database: {
    auth: { getUser: () => Promise.resolve({ data: { user: { id: "user-1" } }, error: null }) },
    from,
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
  queries = [];
  cacheReply = () => EMPTY;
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

for (const [name, body] of [["photo", { ...PHOTO, lookup: true }], ["streamed", STREAMED]] as const) {
  test(`${name}: one budget, and the fallback gets only what is left of it`, async () => {
    gemini = () => new Promise(() => {});
    assert.ok((await answer(body)).error);
    const [budget, split, ...others] = timeouts;
    assert.ok(budget > 11_000 && budget <= 12_000);
    assert.equal(split, 8000);
    assert.deepEqual(others, []);
    assert.equal(named("refund_free_entry").length, 1);
  });
}

for (const [name, body, reply] of [["photo", PHOTO, ITEMS], ["streamed", STREAMED, FOODS]] as const) {
  test(`${name}: an answer that arrives after the budget does not count`, async () => {
    obeysSignal = false;
    gemini = () => new Promise((resolve) => setTimeout(resolve, 200, reply));
    assert.ok((await answer(body)).error);
    await new Promise((resolve) => setTimeout(resolve, 120));
    assert.equal(named("refund_free_entry").length, 1);
  });
}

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

const BANANA = { textLine: "banana", stream: true };
const SHARED = {
  items: [{ label: "Banana", source: "CoFID", confidence: 0.9, macros: MACROS, reasoning: { dataSource: "UK Food Data" } }],
  totals: MACROS,
  mealName: "Snack",
};
const bananaFoods = { foods: [{ name: "banana", kind: "generic", query: "banana", amount: "1", grams: 118, count: 1, confidence: 0.9, macros: MACROS }] };
const bananaPick = { picks: [{ item: 0, ids: ["uk:14-318"], match: "same", grams: 118 }] };
const askBanana = () => {
  const replies = [bananaFoods, bananaPick];
  gemini = () => Promise.resolve(replies.shift());
};
const cached = (method: string) => queries.filter((query) => query.table === CACHE && query.method === method);

for (const pro of [false, true]) {
  test(`a shared answer needs no AI and ${pro ? "has no count for Pro" : "counts as 1"}`, async () => {
    rpc.has_active_entitlement.data = pro;
    let asked = 0;
    gemini = () => Promise.reject(new Error(`asked ${++asked}`));
    cacheReply = () => ({ data: { value: SHARED, expires_at: "2999-01-01" }, error: null });
    const text = await (await request(BANANA)).text();
    await Promise.all(background);
    assert.deepEqual(text.match(/^event: .*/gm), ["event: result"]);
    assert.deepEqual(JSON.parse(text.match(/data: (.*)/)![1]), {
      resolved: SHARED.items,
      totals: SHARED.totals,
      mealName: "Snack",
      ...(!pro && { freeEntries: COUNT }),
    });
    assert.equal(asked, 0);
    assert.deepEqual(calls.map((call) => call.name), [
      "has_active_entitlement",
      ...(pro ? [] : ["claim_free_entry"]),
      "check_and_record_usage",
    ]);
    const usage = queries.find(({ table, method }) => table === "api_usage" && method === "update")!.args[0];
    assert.deepEqual([usage.status, usage.tokens_used, usage.cost_cents], ["success", 0, 0]);
    assert.equal(cached("upsert").length, 0);
  });
}

test("a line nobody asked about goes to the AI and is saved", async () => {
  askBanana();
  const result = await answer(BANANA);
  assert.equal(result.resolved[0].source, "CoFID");
  assert.deepEqual(result.freeEntries, COUNT);
  assert.equal(cached("upsert").length, 1);
  assert.deepEqual(cached("upsert")[0].args[0].value, { items: result.resolved, totals: result.totals });
});

test("an answer from the fallback AI call is not saved", async () => {
  gemini = () => Promise.resolve(SHARED);
  assert.deepEqual((await answer(BANANA)).resolved, SHARED.items);
  assert.equal(cached("select").length, 1);
  assert.equal(cached("upsert").length, 0);
});

test("the zeros shown when the AI is down are not saved", async () => {
  assert.ok((await answer(BANANA)).error);
  assert.equal(cached("upsert").length, 0);
});

for (const broken of ["select", "upsert"]) {
  test(`a failed cache ${broken} still answers`, async () => {
    askBanana();
    cacheReply = (method) => method === broken ? { data: null, error: { message: "down" } } : EMPTY;
    const result = await answer(BANANA);
    assert.equal(result.error, undefined);
    assert.equal(result.resolved[0].source, "CoFID");
    assert.deepEqual(result.freeEntries, COUNT);
  });
}

test("a slow save does not hold the answer back and outlives the response", async () => {
  askBanana();
  const { promise, resolve: save } = Promise.withResolvers<unknown>();
  cacheReply = (method) => method === "upsert" ? promise : EMPTY;
  assert.match(await (await request(BANANA)).text(), /event: result/);
  assert.equal(cached("delete").length, 0);
  save(EMPTY);
  await Promise.all(background);
  assert.equal(cached("delete").length, 1);
});

test("a lookup that ends after the budget is still saved", async () => {
  askBanana();
  obeysSignal = false;
  const reply = gemini;
  gemini = () => new Promise((resolve) => setTimeout(resolve, 100)).then(reply);
  assert.ok((await answer(BANANA)).error);
  await new Promise((resolve) => setTimeout(resolve, 150));
  assert.equal(cached("upsert").length, 1);
  assert.equal(named("refund_free_entry").length, 1);
});

for (const [name, body, reply] of [
  ["a photo", PHOTO, ITEMS],
  ["a photo with lookup", { ...PHOTO, lookup: true }, FOODS],
  ["a correction", CORRECTION, { ...FOODS, change: "amount", newAmount: 200 }],
] as const) {
  test(`${name} never touches the shared answers`, async () => {
    gemini = () => Promise.resolve(reply);
    assert.equal((await answer(body)).error, undefined);
    assert.equal(queries.some(({ table }) => table === CACHE), false);
  });
}
