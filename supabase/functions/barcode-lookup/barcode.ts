/** The scanned digits (EAN-8 up to GTIN-14), or null if the request has no usable barcode. */
export function parseBarcode(body: unknown): string | null {
  const barcode = (body as { barcode?: unknown } | null)?.barcode;
  if (typeof barcode !== "string") return null;
  const trimmed = barcode.trim();
  return /^\d{8,14}$/.test(trimmed) ? trimmed : null;
}
