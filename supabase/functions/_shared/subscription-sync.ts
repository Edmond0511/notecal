// Shared upsert for the `subscriptions` table.
//
// Two callers write to `subscriptions`: the RC webhook (push from RC) and the
// reconcile edge fn (pull from RC's REST API after sign-in, used as a safety
// net when a webhook is lost or arrives with a different app_user_id). Both
// must agree on the conflict key, status mapping, and shape of the row —
// otherwise the safety net races with the webhook and we get duplicate rows
// or stale statuses. Keep this helper pure: no env reads, no fallbacks.

import type { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

// Mirrors the CHECK constraint on `subscriptions.status`.
export type SubscriptionStatus =
  | "active"
  | "in_trial"
  | "in_grace_period"
  | "on_hold"
  | "paused"
  | "cancelled"
  | "expired"
  | "refunded";

export interface SubscriptionRecord {
  user_id: string;
  rc_app_user_id: string;
  entitlement_id: string;
  product_id: string | null;
  status: SubscriptionStatus;
  expires_at: string | null;
  original_purchase_at: string | null;
  environment: "production" | "sandbox";
  raw_event: unknown;
}

export async function upsertSubscription(
  adminClient: SupabaseClient,
  record: SubscriptionRecord,
): Promise<{ error: unknown }> {
  const { error } = await adminClient
    .from("subscriptions")
    .upsert(
      { ...record, updated_at: new Date().toISOString() },
      { onConflict: "user_id,entitlement_id" },
    );
  return { error };
}
