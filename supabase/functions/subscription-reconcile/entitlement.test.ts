import assert from "node:assert/strict";
import { test } from "node:test";
import { type RcSubscriber, readEntitlement } from "./entitlement.ts";

const now = Date.parse("2026-06-15T12:00:00Z");
const PAST = "2026-06-14T12:00:00Z";
const FUTURE = "2026-06-20T12:00:00Z";
const BOUGHT = "2026-05-14T12:00:00Z";

const read = (subscriber: RcSubscriber | undefined) => readEntitlement(subscriber, "pro", now);

function monthly(expires: string, details = {}): RcSubscriber {
  return {
    entitlements: {
      pro: { expires_date: expires, grace_period_expires_date: null, product_identifier: "monthly", purchase_date: BOUGHT },
    },
    non_subscriptions: {},
    subscriptions: {
      monthly: {
        grace_period_expires_date: null,
        is_sandbox: false,
        period_type: "normal",
        purchase_date: BOUGHT,
        refunded_at: null,
        ...details,
      },
    },
  };
}

function lifetime(entitlement = {}): RcSubscriber {
  return {
    entitlements: {
      pro: { expires_date: null, grace_period_expires_date: null, product_identifier: "lifetime", purchase_date: BOUGHT, ...entitlement },
    },
    non_subscriptions: { lifetime: [{ is_sandbox: true, purchase_date: BOUGHT }] },
    subscriptions: {},
  };
}

test("a lifetime purchase is active with no expiry", () => {
  assert.deepEqual(read(lifetime()), {
    status: "active",
    product_id: "lifetime",
    expires_at: null,
    original_purchase_at: "2026-05-14T12:00:00.000Z",
    environment: "sandbox",
  });
});

test("a current monthly plan is active until its expiry", () => {
  assert.deepEqual(read(monthly(FUTURE)), {
    status: "active",
    product_id: "monthly",
    expires_at: "2026-06-20T12:00:00.000Z",
    original_purchase_at: "2026-05-14T12:00:00.000Z",
    environment: "production",
  });
});

test("a current trial is in_trial, in the sandbox too", () => {
  const { status, environment } = read(monthly(FUTURE, { period_type: "trial", is_sandbox: true }));
  assert.deepEqual({ status, environment }, { status: "in_trial", environment: "sandbox" });
});

test("a past expiry is expired", () => {
  const { status, expires_at } = read(monthly(PAST));
  assert.deepEqual({ status, expires_at }, { status: "expired", expires_at: "2026-06-14T12:00:00.000Z" });
});

test("a grace period keeps access until it ends", () => {
  const { status, expires_at } = read(monthly(PAST, { grace_period_expires_date: FUTURE }));
  assert.deepEqual({ status, expires_at }, { status: "in_grace_period", expires_at: "2026-06-20T12:00:00.000Z" });
  assert.equal(read(monthly(PAST, { grace_period_expires_date: PAST })).status, "expired");
});

test("a refunded plan gets no grace period", () => {
  assert.equal(read(monthly(PAST, { grace_period_expires_date: FUTURE, refunded_at: PAST })).status, "expired");
});

test("no pro entitlement is not active", () => {
  const { non_subscriptions } = lifetime();
  for (const subscriber of [undefined, {}, { entitlements: {}, subscriptions: {}, non_subscriptions }]) {
    const { status, product_id } = read(subscriber);
    assert.deepEqual({ status, product_id }, { status: "expired", product_id: null });
  }
});

test("a missing or malformed expiry is not active", () => {
  for (const expires_date of [undefined, "", "not a date", 4102444800000 as unknown as string]) {
    const { status, expires_at } = read(lifetime({ expires_date, grace_period_expires_date: FUTURE }));
    assert.deepEqual({ status, expires_at }, { status: "expired", expires_at: null });
  }
});

test("a malformed purchase date does not block access", () => {
  const { status, original_purchase_at } = read(monthly(FUTURE, { purchase_date: "not a date" }));
  assert.deepEqual({ status, original_purchase_at }, { status: "active", original_purchase_at: "2026-05-14T12:00:00.000Z" });
});
