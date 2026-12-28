// The most FatSecret returns in one page.
export const MAX_RESULTS = 50;
const DEFAULT_LIMIT = 15;
const MAX_QUERY = 100;
const FOOD_ID = /^[1-9]\d{0,18}$/;

export type ParsedRequest =
  | { mode: "detail"; foodId: string }
  | { mode: "search"; query: string; limit: number }
  | { mode: "invalid"; error: string };

export function parseRequest(body: unknown): ParsedRequest {
  if (typeof body !== "object" || body === null) return invalid("invalid_request");
  const { query, limit, mode, foodId } = body as Record<string, unknown>;

  if (foodId != null && typeof foodId !== "string") return invalid("Invalid foodId");
  if (query != null && typeof query !== "string") return invalid("invalid_request");
  if (limit != null && !Number.isInteger(limit)) return invalid("invalid_request");

  if (mode === "detail" && foodId) {
    return FOOD_ID.test(foodId) ? { mode, foodId } : invalid("Invalid foodId");
  }
  if (!query || query.trim().length < 2) return invalid("Query must be at least 2 characters");
  if (query.length > MAX_QUERY) return invalid("Query too long (max 100 chars)");
  return { mode: "search", query: query.trim(), limit: clampLimit(limit as number | null | undefined) };
}

function clampLimit(limit: number | null | undefined): number {
  return Math.min(Math.max(limit ?? DEFAULT_LIMIT, 1), MAX_RESULTS);
}

function invalid(error: string): ParsedRequest {
  return { mode: "invalid", error };
}
