import assert from "node:assert/strict";
import { test } from "node:test";
import {
  appliesTo,
  expiresAt,
  isLate,
  mapStatus,
  type RcEvent,
  secretMatches,
  type StoredSubscription,
} from "./event.ts";

const DAY = 86_400_000;
const start = Date.parse("2026-12-01T00:00:00Z");
const iso = (ms: number) => new Date(ms).toISOString();

function rcEvent(type: string, fields: Partial<RcEvent> = {}): RcEvent {
  return {
    type,
    app_user_id: "3f2b8c1e-5a4d-4e6f-8b7a-9c0d1e2f3a4b",
    event_timestamp_ms: start + DAY,
    product_id: "notecal_pro_monthly_999",
    entitlement_ids: ["pro"],
    purchased_at_ms: start,
    expiration_at_ms: start + 30 * DAY,
    environment: "PRODUCTION",
    ...fields,
  };
}

function stored(fields: Partial<StoredSubscription> = {}): StoredSubscription {
  return {
    status: "active",
    product_id: "notecal_pro_monthly_999",
    expires_at: iso(start + 30 * DAY),
    original_purchase_at: iso(start),
    updated_at: iso(start),
    raw_event: { event_timestamp_ms: start },
    ...fields,
  };
}

const refund = rcEvent("CANCELLATION", { cancel_reason: "CUSTOMER_SUPPORT" });
const lifetime = { product_id: "notecal_pro_lifetime_7999", expires_at: null };

test("a refund ends access at the time of the refund", () => {
  assert.equal(mapStatus(refund), "refunded");
  assert.equal(expiresAt(refund), iso(start + DAY));
  assert.equal(appliesTo(refund, stored()), true);
});

test("other cancellations keep access until it expires", () => {
  for (const cancel_reason of ["UNSUBSCRIBE", "BILLING_ERROR", "PRICE_INCREASE", "UNKNOWN"]) {
    assert.equal(mapStatus(rcEvent("CANCELLATION", { cancel_reason })), null);
  }
});

test("maps the other lifecycle events", () => {
  const expected = {
    INITIAL_PURCHASE: "active",
    RENEWAL: "active",
    REFUND_REVERSED: "active",
    BILLING_ISSUE: "in_grace_period",
    EXPIRATION: "expired",
    SUBSCRIPTION_PAUSED: null,
  };
  for (const [type, status] of Object.entries(expected)) {
    assert.equal(mapStatus(rcEvent(type)), status, type);
    assert.equal(expiresAt(rcEvent(type)), iso(start + 30 * DAY));
  }
});

test("a lifetime purchase never expires", () => {
  const purchase = rcEvent("NON_RENEWING_PURCHASE", { ...lifetime, expiration_at_ms: null });
  assert.equal(mapStatus(purchase), "active");
  assert.equal(expiresAt(purchase), null);
});

test("only an event about the lifetime purchase changes it", () => {
  const later = { purchased_at_ms: start + 40 * DAY };
  for (const type of ["RENEWAL", "EXPIRATION", "BILLING_ISSUE"]) {
    assert.equal(appliesTo(rcEvent(type, later), stored(lifetime)), false, type);
  }
  assert.equal(appliesTo({ ...refund, ...later }, stored(lifetime)), false);
  assert.equal(appliesTo({ ...refund, product_id: lifetime.product_id }, stored(lifetime)), true);
});

test("a refund of an earlier period leaves the current one alone", () => {
  const renewed = stored({ original_purchase_at: iso(start + 30 * DAY), expires_at: iso(start + 60 * DAY) });
  assert.equal(appliesTo(refund, renewed), false);
  assert.equal(appliesTo(refund, { ...renewed, status: "expired" }), true);
});

test("an earlier event does not overwrite a refund, but the next renewal does", () => {
  const refunded = stored({ status: "refunded", raw_event: refund });
  assert.equal(isLate(rcEvent("RENEWAL", { event_timestamp_ms: start }), refunded), true);
  assert.equal(appliesTo(rcEvent("RENEWAL", { event_timestamp_ms: start, expiration_at_ms: start + 60 * DAY }), refunded), false);
  assert.equal(isLate(rcEvent("RENEWAL", { event_timestamp_ms: start + 30 * DAY }), refunded), false);
});

const yearly = {
  product_id: "notecal_pro_yearly_3999",
  purchased_at_ms: start + DAY,
  expiration_at_ms: start + 366 * DAY,
};
const upgraded = stored({
  product_id: yearly.product_id,
  original_purchase_at: iso(yearly.purchased_at_ms),
  expires_at: iso(yearly.expiration_at_ms),
  raw_event: { event_timestamp_ms: start + DAY },
});

test("a longer purchase replaces a renewal that was charged early", () => {
  const early = { original_purchase_at: iso(start + 2 * DAY), expires_at: iso(start + 32 * DAY) };
  for (const status of ["active", "in_trial", "in_grace_period"] as const) {
    const row = stored({ ...early, status });
    assert.equal(appliesTo(rcEvent("RENEWAL", yearly), row), true);
    const purchase = { ...lifetime, purchased_at_ms: start + DAY, expiration_at_ms: null };
    assert.equal(appliesTo(rcEvent("NON_RENEWING_PURCHASE", purchase), row), true);
  }
});

test("a retried upgrade applies after its product change was stored", () => {
  const change = rcEvent("PRODUCT_CHANGE", { event_timestamp_ms: start + DAY + 1_000 });
  assert.equal(appliesTo(change, stored()), true);
  assert.equal(appliesTo(rcEvent("RENEWAL", yearly), stored({ raw_event: change })), true);
});

test("events about the old product do not shorten an upgrade", () => {
  const later = { event_timestamp_ms: start + DAY + 1_000 };
  for (const type of ["PRODUCT_CHANGE", "EXPIRATION", "BILLING_ISSUE"]) {
    assert.equal(appliesTo(rcEvent(type, later), upgraded), false, type);
    const early = { ...later, purchased_at_ms: start + 2 * DAY, expiration_at_ms: start + 32 * DAY };
    assert.equal(appliesTo(rcEvent(type, early), upgraded), false, `${type} after an early renewal`);
  }
  assert.equal(appliesTo({ ...refund, ...later, ...yearly }, upgraded), true);
});

test("a repeated event is applied again with the same result", () => {
  assert.equal(isLate(refund, stored({ raw_event: refund })), false);
});

test("compares with the save time when the row came from a reconcile", () => {
  const reconciled = stored({ raw_event: {}, updated_at: iso(start + 2 * DAY) });
  assert.equal(isLate(refund, reconciled), true);
  assert.equal(isLate({ ...refund, event_timestamp_ms: start + 2 * DAY - 5_000 }, reconciled), false);
});

test("a transfer changes no status itself and is late only against newer rows", () => {
  const transfer: RcEvent = {
    type: "TRANSFER",
    event_timestamp_ms: start + DAY,
    transferred_from: ["00005A1C-6091-4F81-BE77-F0A83A271AB6"],
    transferred_to: ["4BEDB450-8EF2-11E9-B475-0800200C9A66"],
  };
  assert.equal(mapStatus(transfer), null);
  assert.equal(isLate(transfer, stored()), false);
  assert.equal(isLate(transfer, stored({ raw_event: { event_timestamp_ms: start + 2 * DAY } })), true);
});

test("accepts only the exact secret", () => {
  assert.equal(secretMatches("Bearer secret", "Bearer secret"), true);
  for (const wrong of ["", "Bearer", "Bearer secreT", "Bearer secret "]) {
    assert.equal(secretMatches(wrong, "Bearer secret"), false);
  }
});
