const REFUND_WAIT_MS = 1000;

export interface FreeEntry {
  /** Returns the response that refuses the request, or null to go on. */
  claim(supabase: any, userId: string, cors: Record<string, string>): Promise<Response | null>;
  /** Keeps the claim. Spread the result into the success body. */
  served(): { freeEntries?: { used: number; limit: number } };
  /** Refunds the claim unless it was served. A stream calls it before its last event. */
  settle(): Promise<void>;
  /** Keeps the worker alive for a stream, so a client that leaves early still gets its refund. */
  settleAfter(work: Promise<unknown>): void;
}

export async function withFreeEntry(
  handle: (entry: FreeEntry) => Promise<Response>,
): Promise<Response> {
  let refund: (() => Promise<void>) | null = null;
  let freeEntries: { used: number; limit: number } | undefined;
  let work: Promise<unknown> | null = null;
  let refunding: Promise<void> | undefined;
  const refundOnce = () => refunding ??= refund?.();

  const entry: FreeEntry = {
    async claim(supabase, userId, cors) {
      try {
        const pro = await supabase.rpc("has_active_entitlement", {
          p_user_id: userId,
          p_entitlement: "pro",
        });
        if (pro.error) throw pro.error;
        if (pro.data === true) return null;

        const { data, error } = await supabase.rpc("claim_free_entry", { p_user_id: userId });
        if (error) throw error;
        const row = Array.isArray(data) ? data[0] : data;
        if (!row) throw new Error("claim_free_entry returned no row");

        freeEntries = { used: row.used, limit: row.entry_limit };
        if (!row.allowed) return refusal(row.reason, freeEntries, cors);
        refund = () => refundEntry(supabase, userId, row.claim_day);
        return null;
      } catch (error) {
        console.error("[FreeEntries] Check failed, failing closed:", error);
        return json({ error: "entitlement_check_unavailable" }, 503, cors);
      }
    },
    served() {
      refund = null;
      return freeEntries ? { freeEntries } : {};
    },
    async settle() {
      let timer: ReturnType<typeof setTimeout> | undefined;
      const limit = new Promise((resolve) => timer = setTimeout(resolve, REFUND_WAIT_MS));
      await Promise.race([refundOnce(), limit]);
      clearTimeout(timer);
    },
    settleAfter(promise) {
      work = promise;
    },
  };

  try {
    return await handle(entry);
  } finally {
    const settled = Promise.resolve(work).then(refundOnce, refundOnce);
    (globalThis as any).EdgeRuntime?.waitUntil(settled);
    if (!work) await entry.settle();
  }
}

interface Rated {
  confidence: number;
  macros: { kcal: number; protein: number; fat: number; carbs: number };
}

/** Water has no macros and a typed line can ask for confidence 0, so either one above 0 is enough. */
export function hasFood(items: Rated[]): boolean {
  return items.some(({ confidence, macros: { kcal, protein, fat, carbs } }) =>
    [confidence, kcal, protein, fat, carbs].some((value) => value > 0)
  );
}

async function refundEntry(supabase: any, userId: string, day: string): Promise<void> {
  try {
    const { error } = await supabase.rpc("refund_free_entry", { p_user_id: userId, p_day: day });
    if (error) throw error;
  } catch (error) {
    console.error("[FreeEntries] Refund failed:", error);
  }
}

function refusal(
  reason: string,
  freeEntries: { used: number; limit: number },
  cors: Record<string, string>,
): Response {
  if (reason === "limit_reached") {
    return json(
      { error: "entitlement_required", reason: "free_entries_used", freeEntries },
      403,
      cors,
    );
  }
  // Released apps only understand minute_limit and day_limit, and stay paused this long even after buying Pro.
  return json(
    { error: "rate_limit_exceeded", reason: "day_limit", retryAfterSeconds: 300, freeEntries },
    429,
    { ...cors, "Retry-After": "300" },
  );
}

function json(body: unknown, status: number, headers: Record<string, string>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...headers, "Content-Type": "application/json" },
  });
}
