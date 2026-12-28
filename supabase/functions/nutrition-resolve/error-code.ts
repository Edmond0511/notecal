export type ErrorCode =
  | "ai_not_configured"
  | "ai_timeout"
  | "ai_unavailable"
  | "ai_request_failed"
  | "ai_bad_response"
  | "internal_error";

const CODES: [RegExp, ErrorCode][] = [
  [/^GEMINI_API_KEY_NOT_CONFIGURED$/, "ai_not_configured"],
  [/^All Gemini models unavailable$|^Gemini failed: status (429|503)$/, "ai_unavailable"],
  [/^Gemini (API error|failed): (status )?\d+$/, "ai_request_failed"],
  [/^Gemini (returned|response|failed: broken JSON)|Gemini response$/, "ai_bad_response"],
];

export function errorCode(error: unknown): ErrorCode {
  if (!(error instanceof Error)) return "internal_error";
  if (error.name === "TimeoutError") return "ai_timeout";
  if (error.name === "SyntaxError") return "ai_bad_response";
  return CODES.find(([pattern]) => pattern.test(error.message))?.[1] ?? "internal_error";
}

// Built-in errors can quote the value they failed on, so only their name is safe to log.
export function errorDetail(error: unknown): string {
  if (!(error instanceof Error)) return "unknown error";
  return error.name === "Error" ? error.message : error.name;
}
