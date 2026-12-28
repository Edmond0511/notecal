export async function checkAiBlock(
  supabase: any,
  userId: string,
  cors: Record<string, string>,
): Promise<Response | null> {
  const { data, error } = await supabase
    .from("ai_blocks")
    .select("user_id")
    .eq("user_id", userId)
    .maybeSingle();

  if (error) {
    console.error("[AiBlock] Lookup failed, failing closed:", error);
    return new Response(
      JSON.stringify({ error: "ai_block_check_unavailable" }),
      {
        status: 503,
        headers: { ...cors, "Content-Type": "application/json" },
      },
    );
  }
  if (!data) return null;

  // Released apps only understand minute_limit and day_limit.
  return new Response(
    JSON.stringify({
      error: "rate_limit_exceeded",
      reason: "day_limit",
      retryAfterSeconds: 3600,
    }),
    {
      status: 429,
      headers: {
        ...cors,
        "Content-Type": "application/json",
        "Retry-After": "3600",
      },
    },
  );
}
