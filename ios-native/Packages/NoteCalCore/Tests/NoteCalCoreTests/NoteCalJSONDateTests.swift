import Foundation
import NoteCalCore
import Testing

private func encode(_ dates: [Date]) throws -> [String] {
    try JSONDecoder().decode([String].self, from: NoteCalJSON.encoder.encode(dates))
}

private func decode(_ strings: [String]) throws -> [Date] {
    try NoteCalJSON.decoder.decode([Date].self, from: JSONEncoder().encode(strings))
}

private func date(ms: Int) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

struct NoteCalJSONDateTests {
    @Test func randomDatesNeverDrift() throws {
        // 1900 to 2100
        let original = (0..<10_000).map { _ in date(ms: .random(in: -2_208_988_800_000...4_102_444_800_000)) }
        let firstJSON = try NoteCalJSON.encoder.encode(original)
        var dates = original
        for _ in 0..<100 {
            dates = try NoteCalJSON.decoder.decode([Date].self, from: NoteCalJSON.encoder.encode(dates))
        }
        #expect(dates == original)
        #expect(try NoteCalJSON.encoder.encode(dates) == firstJSON)
    }

    @Test func everyMillisecondMatchesItsDigits() throws {
        let base = 1_768_465_800_000
        let strings = (0..<1000).map { "2026-01-15T08:30:00.\(String(format: "%03d", $0))Z" }
        #expect(try encode((0..<1000).map { date(ms: base + $0) }) == strings)
        #expect(try decode(strings) == (0..<1000).map { date(ms: base + $0) })
    }

    @Test(arguments: [
        "2026-01-15T08:30:00.000Z", "2026-01-15T08:31:00.250Z", "2026-01-15T08:31:40.000Z", "2026-01-15T08:00:00.123Z",
        "2026-01-01T00:00:00.000Z", "2025-06-01T08:00:00.000Z",
    ])
    func rnFixtureStringsReencodeIdentically(_ string: String) throws {
        #expect(try encode(decode([string])) == [string])
    }

    // Expected strings come from `new Date(ms).toISOString()` in Node.
    @Test(arguments: [
        (1_767_225_599_999, "2025-12-31T23:59:59.999Z"), (1_767_225_600_000, "2026-01-01T00:00:00.000Z"),
        (1_709_251_199_999, "2024-02-29T23:59:59.999Z"), (-1, "1969-12-31T23:59:59.999Z"), (-1000, "1969-12-31T23:59:59.000Z"),
        (978_307_199_999, "2000-12-31T23:59:59.999Z"),
    ])
    func boundariesMatchJS(ms: Int, string: String) throws {
        #expect(try encode([date(ms: ms)]) == [string])
        #expect(try decode([string]) == [date(ms: ms)])
    }

    @Test func encodeRoundsToTheNearestMillisecond() throws {
        let base = Date(timeIntervalSince1970: 1_767_225_599)
        #expect(try encode([base + 0.9994, base + 0.9996, base + 0.0004]) == [
            "2025-12-31T23:59:59.999Z", "2026-01-01T00:00:00.000Z", "2025-12-31T23:59:59.000Z",
        ])
    }

    @Test(arguments: [
        ("2026-01-15T08:30:00.5+00:00", 500), ("2026-01-15T08:30:00.12+00:00", 120), ("2026-01-15T08:30:00.123999+00:00", 123),
        ("2026-01-15T10:30:00.007+02:00", 7), ("2026-01-15T08:30:00+00:00", 0),
    ])
    func decodesPostgresFractionsAndOffsets(string: String, ms: Int) throws {
        #expect(try decode([string]) == [date(ms: 1_768_465_800_000 + ms)])
    }

    @Test(arguments: ["", "2026-01-15", "2026-01-15T08:30:00.Z", "2026-01-15T08:30:00.12x4Z", "not a date"])
    func rejectsInvalidDates(_ string: String) {
        #expect(throws: DecodingError.self) { try decode([string]) }
    }
}
