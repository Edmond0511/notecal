import Foundation
import Testing
@testable import NoteCalCore

@Test func decodesRNMacrosJSONAndRoundTrips() throws {
    let json = #"{"kcal":165,"protein":31,"fat":3.6,"carbs":0,"sodium":74}"#.data(using: .utf8)!
    let macros = try JSONDecoder().decode(Macros.self, from: json)
    #expect(macros == Macros(kcal: 165, protein: 31, fat: 3.6, carbs: 0, sodium: 74))

    let reencoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(macros)) as! [String: Double]
    #expect(reencoded == ["kcal": 165, "protein": 31, "fat": 3.6, "carbs": 0, "sodium": 74])
}

// Shape of a persisted RN store entry (JSON.stringify of Entry with Date fields).
private let rnEntryJSON = #"""
{"id":"1768465800000","date":"20260115","rawText":"- chicken breast, 150g","inlineKcal":null,"status":"ok",
 "items":[{"id":"1768465800000-item-0-1768465801234","entryId":"1768465800000","label":"Chicken breast","prep":"grilled",
  "qty":150,"unit":"g","servings":1,"source":"FDC","sourceId":"171477",
  "macros":{"kcal":247.5,"protein":46.5,"fat":5.4,"carbs":0,"sodium":111},
  "confidence":0.92,"citations":[{"provider":"USDA","url":"https://fdc.nal.usda.gov/food/171477"}],
  "reasoning":{"interpretation":"Grilled chicken breast","assumptions":["Skinless"],"confidenceAnalysis":"Common food"}}],
 "createdAt":"2026-01-15T08:30:00.000Z","updatedAt":"2026-01-15T08:30:01.250Z"}
"""#

private func keys(_ data: Data) throws -> Set<String> {
    Set((try JSONSerialization.jsonObject(with: data) as! [String: Any]).keys)
}

@Test func decodesRNEntryAndRoundTripsKeys() throws {
    let data = Data(rnEntryJSON.utf8)
    let entry = try NoteCalJSON.decoder.decode(Entry.self, from: data)
    #expect(entry.status == .ok && entry.inlineKcal == nil && entry.errorReason == nil)
    #expect(entry.items[0].source == .fdc && entry.items[0].macros.protein == 46.5)
    #expect(entry.updatedAt.timeIntervalSince1970 == 1_768_465_801.25)

    let encoded = try NoteCalJSON.encoder.encode(entry)
    // Swift omits nil optionals where JS keeps `null`; both read back as absent in RN.
    #expect(try keys(encoded) == keys(data).subtracting(["inlineKcal"]))
    let item = (try JSONSerialization.jsonObject(with: encoded) as! [String: Any])["items"] as! [[String: Any]]
    let rnItem = (try JSONSerialization.jsonObject(with: data) as! [String: Any])["items"] as! [[String: Any]]
    #expect(Set(item[0].keys) == Set(rnItem[0].keys))
    #expect(try NoteCalJSON.decoder.decode(Entry.self, from: encoded) == entry)
}

@Test func encodesDatesLikeToISOString() throws {
    let data = try NoteCalJSON.encoder.encode([Date(timeIntervalSince1970: 1_768_465_800)])
    #expect(String(decoding: data, as: UTF8.self) == #"["2026-01-15T08:30:00.000Z"]"#)
}

@Test(arguments: ["2026-01-15T08:30:00.000Z", "2026-01-15T08:30:00Z", "2026-01-15T08:30:00+00:00"])
func decodesISODatesWithAndWithoutFraction(_ iso: String) throws {
    let dates = try NoteCalJSON.decoder.decode([Date].self, from: Data(#"["\#(iso)"]"#.utf8))
    #expect(dates == [Date(timeIntervalSince1970: 1_768_465_800)])
}

@Test func decodeLenientAcceptsStringDecodedAndNull() throws {
    let targets = ManualTargets(kcal: 1800, protein: 140)
    #expect(try NoteCalJSON.decodeLenient(ManualTargets.self, from: #"{"kcal":1800,"protein":140}"#) == targets)
    #expect(try NoteCalJSON.decodeLenient(ManualTargets.self, from: ["kcal": 1800, "protein": 140]) == targets)
    #expect(try NoteCalJSON.decodeLenient(ManualTargets.self, from: nil) == nil)
    #expect(try NoteCalJSON.decodeLenient(ManualTargets.self, from: NSNull()) == nil)
    #expect(throws: DecodingError.self) { try NoteCalJSON.decodeLenient(ManualTargets.self, from: "not json") }
}

@Test func unknownFoodSourceDecodesAndRoundTrips() throws {
    let sources = try NoteCalJSON.decoder.decode([FoodSource].self, from: Data(#"["ai-estimate","FS","FatSecret","USDA","CNF"]"#.utf8))
    #expect(sources == [FoodSource(rawValue: "ai-estimate"), .fs, .fatSecret, .usda, .cnf])
    #expect(String(decoding: try NoteCalJSON.encoder.encode(sources), as: UTF8.self) == #"["ai-estimate","FS","FatSecret","USDA","CNF"]"#)
}

@Test func userGoalsKeepsInputKeysFlat() throws {
    let json = #"""
    {"sex":"female","age":30,"heightCm":165,"weightKg":62,"activityLevel":"extra_active","goalType":"lose",
     "proteinPreference":"high","bmr":1350,"tdee":2565,"targetKcal":2065,"targetProtein":124,"targetFat":69,"targetCarbs":239,
     "manualTargets":null,"createdAt":"2026-01-15T08:30:00.000Z","updatedAt":"2026-01-15T08:30:00.000Z"}
    """#
    let goals = try NoteCalJSON.decoder.decode(UserGoals.self, from: Data(json.utf8))
    #expect(goals.input.activityLevel == .extra_active && goals.proteinPreference == .high && goals.manualTargets == nil)
    #expect(try keys(NoteCalJSON.encoder.encode(goals)) == keys(Data(json.utf8)).subtracting(["manualTargets"]))
}
