import type { SubscriptionRecord } from "../_shared/subscription-sync.ts";

interface RcPurchase {
  period_type?: string;
  is_sandbox?: boolean;
  purchase_date?: string;
  grace_period_expires_date?: string | null;
  refunded_at?: string | null;
}

export interface RcSubscriber {
  entitlements?: Record<
    string,
    {
      expires_date?: string | null;
      grace_period_expires_date?: string | null;
      product_identifier?: string;
      purchase_date?: string;
    } | null | undefined
  >;
  subscriptions?: Record<string, RcPurchase | undefined>;
  non_subscriptions?: Record<string, RcPurchase[] | undefined>;
}

type EntitlementState = Pick<
  SubscriptionRecord,
  "status" | "product_id" | "expires_at" | "original_purchase_at" | "environment"
>;

export function readEntitlement(
  subscriber: RcSubscriber | undefined,
  entitlementId: string,
  now: number,
): EntitlementState {
  const entitlement = subscriber?.entitlements?.[entitlementId];
  const productId = entitlement?.product_identifier ?? null;
  const purchase = productId
    ? subscriber?.subscriptions?.[productId] ?? subscriber?.non_subscriptions?.[productId]?.at(-1)
    : undefined;

  const state: EntitlementState = {
    status: "expired",
    product_id: productId,
    expires_at: toIso(entitlement?.expires_date),
    original_purchase_at: toIso(purchase?.purchase_date) ?? toIso(entitlement?.purchase_date),
    environment: purchase?.is_sandbox ? "sandbox" : "production",
  };

  // Only an explicit null means lifetime. A missing or unreadable date grants nothing.
  if (entitlement?.expires_date === null) return { ...state, status: "active" };
  if (!state.expires_at) return state;

  if (Date.parse(state.expires_at) > now) {
    return { ...state, status: purchase?.period_type === "trial" ? "in_trial" : "active" };
  }

  const graceEnd = toIso(purchase?.grace_period_expires_date) ?? toIso(entitlement?.grace_period_expires_date);
  if (graceEnd && Date.parse(graceEnd) > now && !purchase?.refunded_at) {
    return { ...state, status: "in_grace_period", expires_at: graceEnd };
  }
  return state;
}

function toIso(date: unknown): string | null {
  const ms = typeof date === "string" ? Date.parse(date) : NaN;
  return Number.isFinite(ms) ? new Date(ms).toISOString() : null;
}
