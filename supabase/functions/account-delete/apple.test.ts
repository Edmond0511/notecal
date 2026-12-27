import assert from "node:assert/strict";
import { generateKeyPairSync, verify } from "node:crypto";
import { test } from "node:test";
import { revokeAppleAccess } from "./apple.ts";

const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
const key = { id: "KEY1234567", pem: privateKey.export({ type: "pkcs8", format: "pem" }) as string };

function fakeApple(replies: Record<string, Response>) {
  const calls: { path: string; form: Record<string, string> }[] = [];
  const fetchFn = ((url: string, init: RequestInit) => {
    const path = new URL(url).pathname;
    calls.push({ path, form: Object.fromEntries(init.body as URLSearchParams) });
    return Promise.resolve(replies[path]);
  }) as typeof fetch;
  return { calls, fetchFn };
}

test("trades the code for a refresh token and revokes it", async () => {
  const { calls, fetchFn } = fakeApple({
    "/auth/token": Response.json({ refresh_token: "refresh" }),
    "/auth/revoke": new Response(),
  });
  await revokeAppleAccess("code", key, fetchFn);

  const [token, revoke] = calls;
  assert.deepEqual(calls.map((call) => call.path), ["/auth/token", "/auth/revoke"]);
  assert.equal(token.form.grant_type, "authorization_code");
  assert.equal(token.form.code, "code");
  assert.equal(revoke.form.token, "refresh");
  assert.equal(revoke.form.token_type_hint, "refresh_token");
  assert.equal(revoke.form.client_id, "com.edmond0511.notecal");
});

test("signs the client secret the way Apple checks it", async () => {
  const { calls, fetchFn } = fakeApple({
    "/auth/token": Response.json({ refresh_token: "refresh" }),
    "/auth/revoke": new Response(),
  });
  // Secrets are often pasted with escaped line breaks.
  await revokeAppleAccess("code", { ...key, pem: key.pem.replaceAll("\n", "\\n") }, fetchFn);

  const [header, claims, signature] = calls[0].form.client_secret.split(".");
  const read = (part: string) => JSON.parse(Buffer.from(part, "base64url").toString());
  assert.deepEqual(read(header), { alg: "ES256", kid: "KEY1234567" });
  const { iat, exp, ...rest } = read(claims);
  assert.deepEqual(rest, { iss: "L6M742B8MJ", aud: "https://appleid.apple.com", sub: "com.edmond0511.notecal" });
  assert.equal(exp - iat, 300);
  assert.ok(verify(
    "sha256",
    Buffer.from(`${header}.${claims}`),
    { key: publicKey, dsaEncoding: "ieee-p1363" },
    Buffer.from(signature, "base64url"),
  ));
});

test("throws when Apple refuses the code", async () => {
  const { calls, fetchFn } = fakeApple({ "/auth/token": Response.json({ error: "invalid_grant" }, { status: 400 }) });
  await assert.rejects(revokeAppleAccess("old", key, fetchFn), /invalid_grant/);
  assert.equal(calls.length, 1);
});
