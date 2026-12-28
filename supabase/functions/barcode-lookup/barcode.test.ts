import assert from "node:assert/strict";
import { test } from "node:test";
import { parseBarcode } from "./barcode.ts";

const accepted = {
  "EAN-8": "96385074",
  "UPC-E": "04252614",
  "UPC-A": "042100005264",
  "EAN-13": "4006381333931",
  "Code 128 with a GTIN-14": "10012345678902",
};

for (const [format, barcode] of Object.entries(accepted)) {
  test(`accepts ${format}`, () => assert.equal(parseBarcode({ barcode }), barcode));
}

test("trims spaces around the digits", () => {
  assert.equal(parseBarcode({ barcode: " 96385074\n" }), "96385074");
});

test("returns null for anything else", () => {
  const barcodes = [undefined, null, 96385074, ["96385074"], {}, "", "  ", "1234567", "123456789012345", "ABC12345"];
  for (const barcode of barcodes) assert.equal(parseBarcode({ barcode }), null);
  for (const body of [null, undefined, "96385074", 96385074, []]) assert.equal(parseBarcode(body), null);
});
