export function clientIp(headers: Headers): string {
  // Supabase sets cf-connecting-ip itself on every request.
  return (
    headers.get("cf-connecting-ip")?.trim() ||
    headers.get("x-forwarded-for")?.split(",")[0]?.trim() ||
    "unknown"
  );
}

async function sha256Hex(input: string): Promise<string> {
  const buf = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(input),
  );
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

export async function isWithinLimit(
  supabase: any,
  ip: string,
): Promise<boolean> {
  try {
    const { data, error } = await supabase.rpc("check_and_record_usage", {
      p_user_id: null,
      p_ip_hash: await sha256Hex(ip),
      p_request_type: "precheck",
      p_cost_credits: 1,
    });
    const row = Array.isArray(data) ? data[0] : data;
    if (error || !row) {
      console.error("[auth-precheck] limiter unavailable:", error);
      return false;
    }
    return row.allowed === true;
  } catch (err) {
    console.error("[auth-precheck] limiter unavailable:", err);
    return false;
  }
}
