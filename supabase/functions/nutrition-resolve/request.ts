import type { Macros } from "./lookup/types.ts";

export const MAX_BODY = 10_000_000;
export const MAX_TEXT_LINE = 500;
const MAX_USER_FEEDBACK = 1000;
const MAX_BASE64_IMAGE = 8_000_000;
const MAX_UNIT = 50;
const MAX_QTY = 50_000;

const ALLOWED_IMAGE_MIME_TYPES = new Set(["image/jpeg", "image/jpg", "image/png", "image/webp", "image/heic"]);

// Same ranges as MacrosSchema in index.ts.
const MACRO_MAX = {
  kcal: 20_000, protein: 2000, fat: 2000, carbs: 2000, fiber: 2000,
  sugar: 2000, sodium: 100_000, potassium: 100_000, water: 20_000,
};

export type NutritionRequest =
  | {
    mode: "correction";
    foodText: string;
    currentMacros: Macros & { water?: number };
    userFeedback: string;
    qty?: number;
    unit?: string;
  }
  | { mode: "photo"; base64Image: string; mimeType: string; lookup: boolean }
  | { mode: "text"; foodText: string; stream: boolean };

export type ParsedRequest = { ok: true; request: NutritionRequest } | { ok: false; status: number; error: string };

class RequestError extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

export function parseRequest(body: unknown): ParsedRequest {
  try {
    return { ok: true, request: parse(object(body)) };
  } catch (error) {
    if (error instanceof RequestError) return { ok: false, status: error.status, error: error.message };
    throw error;
  }
}

/** Returns null once the body is larger than `maxBytes`. */
export async function readBody(body: ReadableStream<Uint8Array> | null, maxBytes = MAX_BODY): Promise<string | null> {
  const decoder = new TextDecoder();
  let size = 0;
  let text = "";
  for await (const chunk of body ?? []) {
    size += chunk.byteLength;
    if (size > maxBytes) return null;
    text += decoder.decode(chunk, { stream: true });
  }
  return text + decoder.decode();
}

function parse(body: Record<string, unknown>): NutritionRequest {
  const textLine = string(body.textLine, MAX_TEXT_LINE, "textLine too long");
  const foodText = string(body.foodText, MAX_TEXT_LINE, "foodText too long");
  const userFeedback = string(body.userFeedback, MAX_USER_FEEDBACK, "userFeedback too long");
  const base64Image = string(body.base64Image, MAX_BASE64_IMAGE, "base64Image too large");
  const unit = string(body.unit, MAX_UNIT, "unit too long");
  const mimeType = (string(body.mimeType) || "image/jpeg").toLowerCase();
  const qty = number(body.qty, MAX_QTY);
  const currentMacros = macros(body.currentMacros);
  const correctionMode = boolean(body.correctionMode);
  const photoMode = boolean(body.photoMode);
  const stream = boolean(body.stream);
  const lookup = boolean(body.lookup);

  if (correctionMode) {
    if (!foodText || !currentMacros || !userFeedback) {
      throw new RequestError(400, "Missing required fields for correction");
    }
    return { mode: "correction", foodText, currentMacros, userFeedback, qty, unit };
  }
  if (photoMode && base64Image) {
    if (!ALLOWED_IMAGE_MIME_TYPES.has(mimeType)) throw new RequestError(400, "unsupported_image_mime_type");
    return { mode: "photo", base64Image, mimeType, lookup };
  }
  const entry = (textLine || foodText || "").trim();
  if (!entry) throw new RequestError(400, "Food text is required");
  return { mode: "text", foodText: entry, stream };
}

function invalid(): RequestError {
  return new RequestError(400, "invalid_request");
}

function object(value: unknown): Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw invalid();
  return value as Record<string, unknown>;
}

function string(value: unknown, max = Infinity, tooLong = ""): string | undefined {
  if (value == null) return undefined;
  if (typeof value !== "string") throw invalid();
  if (value.length > max) throw new RequestError(413, tooLong);
  return value;
}

function boolean(value: unknown): boolean {
  if (value != null && typeof value !== "boolean") throw invalid();
  return value === true;
}

function number(value: unknown, max: number): number | undefined {
  if (value == null) return undefined;
  if (typeof value !== "number" || !(value >= 0 && value <= max)) throw invalid();
  return value;
}

function macros(value: unknown): (Macros & { water?: number }) | undefined {
  if (value == null) return undefined;
  const given = object(value);
  const known = Object.entries(MACRO_MAX)
    .map(([key, max]) => [key, number(given[key], max)])
    .filter(([, amount]) => amount !== undefined);
  return Object.fromEntries(known);
}
