import { createHash, timingSafeEqual } from "node:crypto";
import type { SubscriptionStatus } from "../_shared/subscription-sync.ts";

export interface RcEvent {
  type: string;
  app_user_id?: string;
  event_timestamp_ms?: number;
  cancel_reason?: string;
  product_id?: string;
  entitlement_ids?: string[] | null;
  entitlement_id?: string | null;
  expiration_at_ms?: number | null;
  purchased_at_ms?: number | null;
  environment?: "SANDBOX" | "PRODUCTION";
  is_trial_period?: boolean;
  // TRANSFER events carry these instead of app_user_id.
  transferred_from?: string[];
  transferred_to?: string[];
}

/** The columns of a stored `subscriptions` row that decide whether an event applies. */
export interface StoredSubscription {
  status: SubscriptionStatus;
  product_id: string | null;
  expires_at: string | null;
  original_purchase_at: string | null;
  updated_at: string;
  raw_event: { event_timestamp_ms?: number } | null;
}

// A reconcile reads RevenueCat shortly before it saves, so an event from that gap may still be news.
const RECONCILE_GAP_MS = 60_000;

export function mapStatus(event: RcEvent): SubscriptionStatus | null {
  switch (event.type) {
    case "INITIAL_PURCHASE":
    case "TRIAL_STARTED":
      return event.is_trial_period ? "in_trial" : "active";
    case "TRIAL_CONVERTED":
    case "RENEWAL":
    case "PRODUCT_CHANGE":
    case "UNCANCELLATION":
    case "NON_RENEWING_PURCHASE":
    case "REFUND_REVERSED":
      return "active";
    case "CANCELLATION":
      // Other reasons only stop auto-renew: access lasts until `expires_at`, as in the app.
      return event.cancel_reason === "CUSTOMER_SUPPORT" ? "refunded" : null;
    case "BILLING_ISSUE":
      return "in_grace_period";
    case "EXPIRATION":
      return "expired";
    case "REFUND":
      return "refunded";
    default:
      return null;
  }
}

export function expiresAt(event: RcEvent): string | null {
  const ms = mapStatus(event) === "refunded"
    ? event.event_timestamp_ms ?? Date.now()
    : event.expiration_at_ms;
  return ms ? new Date(ms).toISOString() : null;
}

/** True when the stored row already reflects something newer than this event. */
export function isLate(event: RcEvent, row: StoredSubscription): boolean {
  const storedAt = row.raw_event?.event_timestamp_ms ?? Date.parse(row.updated_at) - RECONCILE_GAP_MS;
  return event.event_timestamp_ms !== undefined && event.event_timestamp_ms < storedAt;
}

export function appliesTo(event: RcEvent, row: StoredSubscription): boolean {
  if (!["active", "in_trial", "in_grace_period"].includes(row.status)) return !isLate(event, row);
  // Purchase and event times can both run backwards here: Apple renews up to a day early, and retries arrive late.
  if (isPurchase(event) && outlasts(event, row)) return true;
  return !isLate(event, row) && !isForOtherPurchase(event, row);
}

const isPurchase = (event: RcEvent) => ["active", "in_trial"].includes(mapStatus(event) ?? "");

function outlasts(event: RcEvent, row: StoredSubscription): boolean {
  if (row.expires_at === null) return false;
  return !event.expiration_at_ms || event.expiration_at_ms > Date.parse(row.expires_at);
}

function isForOtherPurchase(event: RcEvent, row: StoredSubscription): boolean {
  if (event.product_id !== row.product_id) {
    if (row.expires_at === null) return true;
    // PRODUCT_CHANGE describes the product being left, not the new one.
    if ((!isPurchase(event) || event.type === "PRODUCT_CHANGE") && !outlasts(event, row)) return true;
  }
  return !!event.purchased_at_ms && !!row.original_purchase_at &&
    event.purchased_at_ms < Date.parse(row.original_purchase_at);
}

export function secretMatches(incoming: string, expected: string): boolean {
  const digest = (text: string) => createHash("sha256").update(text).digest();
  return timingSafeEqual(digest(incoming), digest(expected));
}
