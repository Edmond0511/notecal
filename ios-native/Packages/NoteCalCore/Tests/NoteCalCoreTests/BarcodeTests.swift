import Testing
@testable import NoteCalCore

struct BarcodeTests {
    @Test(arguments: [
        ("04252614", "042100005264"), ("06780708", "067000008078"), ("01234505", "012000003455"),
        ("01234531", "012300000451"), ("01234543", "012340000053"), ("01234558", "012345000058"),
    ])
    func expandsShortCodes(short: String, full: String) { #expect(Barcode.upcA(fromUPCE: short) == full) }

    @Test(arguments: ["", "1234567", "0067000013560", "0425261A"])
    func ignoresOtherCodes(code: String) { #expect(Barcode.upcA(fromUPCE: code) == nil) }
}
