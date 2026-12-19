import Foundation
import Testing
@testable import NoteCalCore

private let now = Date(timeIntervalSince1970: 1_768_465_800)
private let entryId = "1768465800000"
private let day = "20260115"

private struct BuilderCase: CustomTestStringConvertible, @unchecked Sendable {
    let json: [String: Any]
    var testDescription: String { "\(json["fn"]!) \(json["mode"]!): \(json["name"]!)" }

    func decode<T: Decodable>(_ key: String, as type: T.Type = T.self) throws -> T {
        try #require(try NoteCalJSON.decodeLenient(T.self, from: json[key]))
    }
}

private let builderCases: [BuilderCase] = {
    let url = Bundle.module.url(forResource: "entryBuilders", withExtension: "json", subdirectory: "Fixtures")!
    return (try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]).map(BuilderCase.init)
}()

@Test(arguments: builderCases)
private func builtEntryMatchesRN(_ c: BuilderCase) throws {
    let mode = EntryMode(rawValue: c.json["mode"] as! String)!
    let entry: Entry
    switch c.json["fn"] as! String {
    case "barcode":
        entry = EntryBuilders.entry(fromBarcode: try c.decode("source"), servingId: c.json["servingId"] as? String,
                                    entryId: entryId, date: day, mode: mode, now: now)
    case "search":
        let overrides = (c.json["overrides"] as? [String: Double]).map {
            EntryBuilders.MacroOverrides(kcal: $0["kcal"], protein: $0["protein"], fiber: $0["fiber"])
        }
        entry = EntryBuilders.entry(fromSearch: try c.decode("source"), servingGrams: c.json["grams"] as! Double,
                                    macroOverrides: overrides, entryId: entryId, date: day, mode: mode, now: now)
    case "saved":
        entry = EntryBuilders.entry(fromSaved: try c.decode("source"), entryId: entryId, date: day, mode: mode, now: now)
    case "meal":
        entry = EntryBuilders.entry(fromMeal: try c.decode("source"), entryId: entryId, date: day, mode: mode, now: now)
    case "photo":
        let photo: NutritionResolveResponse = try c.decode("source")
        entry = EntryBuilders.entry(fromPhoto: photo.resolved, totals: photo.totals, entryId: entryId, date: day, mode: mode, now: now)
    default:
        let saved = EntryBuilders.savedEntry(from: try c.decode("source"), id: entryId, now: now)
        #expect(try saved == NoteCalJSON.decodeLenient(SavedEntry.self, from: c.json["out"]))
        return
    }
    #expect(try entry == c.decode("out"))
}

@Test func entryBuildersFixtureCoversEveryBuilder() {
    #expect(Set(builderCases.map { $0.json["fn"] as! String }) == ["barcode", "search", "saved", "meal", "photo", "save"])
}

// RN drops the typed grams and overrides, so these expectations come from the scanner's preview math.
private let cup = FatSecretServing(servingId: "cup", description: "1 cup", macros: Macros(kcal: 212.5, protein: 7, fat: 3, carbs: 38))
private let bar = FatSecretServing(servingId: "bar", description: "1 bar", metricAmount: 45, metricUnit: "g",
                                   macros: Macros(kcal: 190, protein: 10.5, fat: 7.2, carbs: 21, sugar: 5.5, sodium: 140))

private func scan(_ servings: [FatSecretServing], servingId: String? = nil, grams: Double?,
                  overrides: EntryBuilders.MacroOverrides? = nil) -> Entry {
    let product = BarcodeProduct(barcode: "0123", foodId: "42", name: "Bar", servings: servings)
    return EntryBuilders.entry(fromBarcode: product, servingId: servingId, grams: grams, macroOverrides: overrides,
                               entryId: "e", date: day, mode: .dash, now: now)
}

@Test func barcodeCustomGramsScaleTheGramServing() {
    let entry = scan([cup, bar], grams: 62.5)
    let item = entry.items[0]
    let expected = Macros(kcal: 264, protein: 14.6, fat: 10, carbs: 29.2, sugar: 7.6, sodium: 194)
    #expect(item.macros == expected && item.originalMacros == expected && entry.inlineKcal == 264)
    #expect(item.qty == 62.5 && item.unit == "g" && item.fsSelectedServingId == nil)
    #expect(item.reasoning?.interpretation.hasSuffix("• Serving: 62.5g") == true)
}

@Test func barcodeOverridesKeepTheScaledValuesForRevert() {
    let entry = scan([bar], grams: 90, overrides: .init(kcal: 400, fiber: 2))
    let item = entry.items[0]
    #expect(item.macros == Macros(kcal: 400, protein: 21, fat: 14.4, carbs: 42, fiber: 2, sugar: 11, sodium: 280))
    #expect(item.originalMacros == Macros(kcal: 380, protein: 21, fat: 14.4, carbs: 42, sugar: 11, sodium: 280))
    #expect(entry.inlineKcal == 400)
}

@Test(arguments: [0, 45, nil] as [Double?])
func barcodeKeepsTheServingWithoutACustomAmount(grams: Double?) {
    #expect(scan([bar], grams: grams) == scan([bar], servingId: "bar", grams: nil))
}

@Test func barcodeServingWithoutGramsCannotBeScaled() {
    #expect(scan([cup, bar], servingId: "cup", grams: 50).items[0].macros == cup.macros)
}
