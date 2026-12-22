import assert from "node:assert/strict";
import { test } from "node:test";
import { safeFetch } from "./safe-fetch.ts";

const PUBLIC = "93.184.215.14";
const opts = { maxBytes: 100, timeoutMs: 1000 };

function fakeFetch(respond: (url: string) => Response) {
  const calls: { url: string; init: RequestInit }[] = [];
  const fetchFn = (async (url: string, init: RequestInit) => {
    calls.push({ url, init });
    return respond(url);
  }) as unknown as typeof fetch;
  return { calls, fetchFn };
}

const redirect = (location: string) => new Response(null, { status: 302, headers: { location } });
const resolvePublic = async () => [PUBLIC];

test("returns a normal page", async () => {
  const { calls, fetchFn } = fakeFetch(
    () => new Response("<p>hi</p>", { headers: { "content-type": "text/html" } }),
  );
  const page = await safeFetch("https://example.com/a", { ...opts, accept: "text/html" }, fetchFn, resolvePublic);

  assert.equal(page?.url, "https://example.com/a");
  assert.equal(page?.contentType, "text/html");
  assert.equal(new TextDecoder().decode(page?.body), "<p>hi</p>");
  assert.equal(calls[0].init.redirect, "manual");
  assert.deepEqual(calls[0].init.headers, {
    "User-Agent": "NoteCal/1.0 (nutrition lookup)",
    Accept: "text/html",
  });
});

test("follows a relative redirect and returns the final url", async () => {
  const { fetchFn } = fakeFetch((url) => (url.endsWith("/a") ? redirect("/b") : new Response("ok")));
  const page = await safeFetch("https://example.com/a", opts, fetchFn, resolvePublic);
  assert.equal(page?.url, "https://example.com/b");
});

test("checks every redirect target before requesting it", async () => {
  for (const location of [
    "https://internal.example.com/",
    "http://example.com/",
    "https://example.com:8080/",
    "https://169.254.169.254/",
  ]) {
    const { calls, fetchFn } = fakeFetch(() => redirect(location));
    const resolveFn = async (host: string) => [host.startsWith("internal") ? "10.0.0.1" : PUBLIC];
    assert.equal(await safeFetch("https://example.com/", opts, fetchFn, resolveFn), null, location);
    assert.equal(calls.length, 1, location);
  }
});

test("follows four redirects and stops at the fifth", async () => {
  const loop = fakeFetch(() => redirect("https://example.com/"));
  assert.equal(await safeFetch("https://example.com/", opts, loop.fetchFn, resolvePublic), null);
  assert.equal(loop.calls.length, 5);

  const chain = fakeFetch((url) => {
    const step = Number(new URL(url).pathname.slice(1));
    return step < 4 ? redirect(`/${step + 1}`) : new Response("ok");
  });
  const page = await safeFetch("https://example.com/0", opts, chain.fetchFn, resolvePublic);
  assert.equal(page?.url, "https://example.com/4");
});

test("stops reading a body past the limit", async () => {
  let pulls = 0;
  let cancelled = false;
  const endless = new ReadableStream({
    pull(controller) {
      pulls++;
      controller.enqueue(new Uint8Array(60));
    },
    cancel() {
      cancelled = true;
    },
  });
  const { fetchFn } = fakeFetch(() => new Response(endless));
  assert.equal(await safeFetch("https://example.com/", opts, fetchFn, resolvePublic), null);
  assert.ok(cancelled);
  assert.ok(pulls <= 3);

  const exact = fakeFetch(() => new Response(new Uint8Array(100)));
  const page = await safeFetch("https://example.com/", opts, exact.fetchFn, resolvePublic);
  assert.equal(page?.body.length, 100);
});

test("refuses unsafe urls without a request", async () => {
  const { calls, fetchFn } = fakeFetch(() => new Response("ok"));
  for (const url of [
    "http://example.com/",
    "https://example.com:8080/",
    "https://user:pass@example.com/",
    "https://127.0.0.1/",
    "https://0x7f.1/",
    "https://8.8.8.8/",
    "https://[2606:4700::1111]/",
    "not a url",
  ]) {
    assert.equal(await safeFetch(url, opts, fetchFn, resolvePublic), null, url);
  }
  assert.equal(calls.length, 0);
});

const allows = async (...addresses: string[]) => {
  const { fetchFn } = fakeFetch(() => new Response("ok"));
  return (await safeFetch("https://example.com/", opts, fetchFn, async () => addresses)) !== null;
};

test("refuses non-public addresses", async () => {
  for (const address of [
    "0.0.0.0", "10.1.2.3", "100.64.0.1", "100.127.255.255", "127.0.0.1", "169.254.169.254",
    "172.16.0.1", "172.31.255.255", "192.0.0.1", "192.0.2.1", "192.88.99.1", "192.168.1.1", "198.18.0.1",
    "198.19.0.1", "198.51.100.1", "203.0.113.1", "224.0.0.1", "240.0.0.1", "255.255.255.255",
    "::", "::1", "::ffff:127.0.0.1", "::ffff:a00:1", "64:ff9b::a00:1", "fc00::1", "fd12::1",
    "fe80::1", "ff02::1", "2001::1", "2001:db8::1", "2002:a00:1::", "3fff::1",
  ]) {
    assert.equal(await allows(address), false, address);
  }
  assert.equal(await allows(PUBLIC, "10.0.0.1"), false);
  assert.equal(await allows(), false);
});

test("allows public addresses next to special ranges", async () => {
  for (const address of [
    "100.63.0.1", "100.128.0.1", "172.15.0.1", "172.32.0.1", "192.0.1.1", "192.0.66.2", "192.0.78.17",
    "198.17.0.1", "198.20.0.1", "2606:4700::1111", "2001:4860:4860::8888", "2a00:1450::1",
  ]) {
    assert.equal(await allows(address), true, address);
  }
});

test("returns null on an error status, a failure or a timeout", async () => {
  const missing = fakeFetch(() => new Response("no", { status: 404 }));
  assert.equal(await safeFetch("https://example.com/", opts, missing.fetchFn, resolvePublic), null);

  const failing = fakeFetch(() => {
    throw new TypeError("network");
  });
  assert.equal(await safeFetch("https://example.com/", opts, failing.fetchFn, resolvePublic), null);

  const keepAlive = setTimeout(() => {}, 1000);
  const hanging = ((_url: string, init: RequestInit) =>
    new Promise((_resolve, reject) => {
      init.signal?.addEventListener("abort", () => reject(init.signal?.reason));
    })) as unknown as typeof fetch;
  assert.equal(await safeFetch("https://example.com/", { ...opts, timeoutMs: 20 }, hanging, resolvePublic), null);
  clearTimeout(keepAlive);
});
