// Receives RevenueCat webhook events and upserts the corresponding row in
// `subscriptions`. Apple is the source of truth for entitlement; we never
// trust the client. Configure the webhook URL in the RC dashboard:
//   https://<project>.supabase.co/functions/v1/revenuecat-webhook
// And set a shared secret in the dashboard, mirrored here as the
// `RC_WEBHOOK_AUTH_HEADER` Supabase function secret.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { upsertSubscription } from "../_shared/subscription-sync.ts";
import {
  appliesTo,
  expiresAt,
  isLate,
  mapStatus,
  type RcEvent,
  secretMatches,
} from "./event.ts";

const STORED_COLUMNS =
  "id, status, product_id, expires_at, original_purchase_at, updated_at, raw_event";

interface RcWebhookBody {
  api_version: string;
  event: RcEvent;
}

serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  // Shared-secret auth. RC sends whatever you put in the dashboard's
  // "Authorization header" field, and we compare it in constant time. No secret =
  // reject every request rather than accepting unauthenticated webhooks.
  const expected = Deno.env.get("RC_WEBHOOK_AUTH_HEADER");
  if (!expected) {
    console.error("[rc-webhook] RC_WEBHOOK_AUTH_HEADER not configured");
    return new Response("server_misconfigured", { status: 500 });
  }
  const incoming = req.headers.get("authorization") ?? "";
  if (!secretMatches(incoming, expected)) {
    return new Response("unauthorized", { status: 401 });
  }

  let body: RcWebhookBody;
  try {
    body = await req.json();
  } catch (e) {
    console.error("[rc-webhook] invalid JSON", e);
    return new Response("bad_request", { status: 400 });
  }

  const event = body?.event;
  if (!event || typeof event.type !== "string") {
    return new Response("bad_request", { status: 400 });
  }

  if (event.type === "TEST") {
    // RC dashboard "Send test event" button. ACK so the dashboard turns green.
    return new Response("ok", { status: 200 });
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  // Mark all outgoing IDs as expired so they lose access immediately. Saving
  // the event keeps their earlier events from being applied after it.
  if (event.type === "TRANSFER") {
    const to = event.transferred_to ?? [];
    const from = (event.transferred_from ?? []).filter((id) => !to.includes(id));
    const { data: rows, error: readError } = await supabase
      .from("subscriptions")
      .select(STORED_COLUMNS)
      .in("rc_app_user_id", from);
    if (readError) {
      console.error("[rc-webhook] TRANSFER read failed", readError);
      return new Response("read_failed", { status: 500 });
    }
    const ids = rows.filter((row) => !isLate(event, row)).map((row) => row.id);
    const { error } = await supabase
      .from("subscriptions")
      .update({ status: "expired", raw_event: event, updated_at: new Date().toISOString() })
      .in("id", ids);
    if (error) {
      console.error("[rc-webhook] TRANSFER expire failed", error);
      return new Response("update_failed", { status: 500 });
    }
    return new Response("ok", { status: 200 });
  }

  if (typeof event.app_user_id !== "string") {
    return new Response("bad_request", { status: 400 });
  }

  const status = mapStatus(event);
  if (!status) {
    // Event type we don't handle — ack so RC doesn't retry.
    console.log("[rc-webhook] ignoring event type", event.type);
    return new Response("ok", { status: 200 });
  }

  // Pick the entitlement id. RC sends `entitlement_ids` for the v1 webhook;
  // older payloads use the singular `entitlement_id`. Default to 'pro'.
  const entitlementId =
    event.entitlement_ids?.[0] ?? event.entitlement_id ?? "pro";

  // Resolve the Supabase user_id. RC's app_user_id should equal the Supabase
  // user UUID (we set this via Purchases.logIn(session.user.id)). If the user
  // hasn't signed in on a device yet they could be on RC's anonymous id
  // ($RCAnonymousID:...) — skip those rows; they'll be reconciled when the
  // user signs in.
  const userId = event.app_user_id;
  if (!isUuid(userId)) {
    console.warn("[rc-webhook] non-UUID app_user_id, skipping", userId);
    return new Response("ok", { status: 200 });
  }

  const { data: row, error: readError } = await supabase
    .from("subscriptions")
    .select(STORED_COLUMNS)
    .eq("user_id", userId)
    .eq("entitlement_id", entitlementId)
    .maybeSingle();
  if (readError) {
    console.error("[rc-webhook] read failed", readError);
    return new Response("read_failed", { status: 500 });
  }
  if (row && !appliesTo(event, row)) {
    console.log("[rc-webhook] event does not apply to the stored row", event.type);
    return new Response("ok", { status: 200 });
  }

  const originalPurchaseAt = event.purchased_at_ms
    ? new Date(event.purchased_at_ms).toISOString()
    : null;
  const environment =
    event.environment === "SANDBOX" ? "sandbox" : "production";

  const { error } = await upsertSubscription(supabase, {
    user_id: userId,
    rc_app_user_id: userId,
    entitlement_id: entitlementId,
    product_id: event.product_id ?? null,
    status,
    expires_at: expiresAt(event),
    original_purchase_at: originalPurchaseAt,
    environment,
    raw_event: event,
  });

  if (error) {
    console.error("[rc-webhook] upsert failed", error);
    // Return 5xx so RC retries.
    return new Response("upsert_failed", { status: 500 });
  }

  return new Response("ok", { status: 200 });
});

function isUuid(s: string): boolean {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);
}
