import Foundation
import Testing
@testable import NoteCalCore

private let clock = Date(timeIntervalSince1970: 1_768_465_800)

private func logged(_ label: String, source: FoodSource = .fs, sourceId: String = "42", qty: Double = 50, kind: String = "dbsearch",
                    secondsAgo: Double = 0, status: EntryStatus = .ok) -> Entry {
    let item = FoodItem(id: "1-\(kind)-0", entryId: "1", label: label, qty: qty, unit: "g", source: source, sourceId: sourceId,
                        macros: Macros(kcal: 100, protein: 5.5, fat: 2, carbs: 10), confidence: 1,
                        extendedNutrientsPer100g: ["iron": 3])
    return Entry(id: "1", date: "20260115", rawText: label, status: status, items: [item], createdAt: clock, updatedAt: clock - secondsAgo)
}

@Test func recentSearchesKeepTheNewestFiveDistinctFoods() {
    let entries = [logged("A"), logged("Scan", kind: "barcode"), logged("a"), logged("Failed", status: .error)]
        + ["B", "C", "D", "E", "F"].map { logged($0) }
    #expect(EntryBuilders.recentSearches(in: entries, clearedAt: nil).map(\.name) == ["A", "B", "C", "D", "E"])
}

@Test func recentSearchesHideWhatWasCleared() {
    let entries = [logged("New"), logged("Old", secondsAgo: 60), logged("Older", secondsAgo: 90)]
    #expect(EntryBuilders.recentSearches(in: entries, clearedAt: clock - 60).map(\.name) == ["New"])
}

@Test(arguments: [(.fs, "42", .fs), (.fdc, "7", .fdc), (.fdc, "x", .off), (.off, "local-a", .off)] as [(FoodSource, String, FoodSource)])
func recentSearchLogsTheSameFoodAgain(source: FoodSource, sourceId: String, expected: FoodSource) throws {
    let result = try #require(EntryBuilders.recentSearches(in: [logged("A", source: source, sourceId: sourceId)], clearedAt: nil).first)
    #expect(result.source == expected && result.foodId == (expected == .fs ? sourceId : nil) && result.fdcId == (expected == .fdc ? 7 : nil))
    let item = EntryBuilders.entry(fromSearch: result, entryId: "2", date: "20260115", mode: .dash, now: clock).items[0]
    #expect(item.macros == Macros(kcal: 100, protein: 5.5, fat: 2, carbs: 10) && item.qty == 50)
    #expect(item.extendedNutrientsPer100g == ["iron": 3])
}

@Test(arguments: [("oz", 5, 141.75, 234), ("lbs", 0.125, 56.7, 94), ("g", 80, 80, 132)] as [(String, Double, Double, Double)])
func recentSearchKeepsTheLoggedUnit(unit: String, qty: Double, grams: Double, kcal: Double) throws {
    let serving = FatSecretServing(servingId: "1", description: "100 g", metricAmount: 100, metricUnit: "g",
                                   macros: Macros(kcal: 165, protein: 31, fat: 3.6, carbs: 0))
    let result = try recent(qty: qty, unit: unit, macros: Macros(kcal: kcal, protein: 1, fat: 1, carbs: 1), fsServings: [serving])
    let amount = EntryBuilders.Amount(result)
    #expect(amount.unit.rawValue == unit && amount.text == NumberFormat.jsString(qty) && amount.customGrams == grams)
    let item = EntryBuilders.entry(fromSearch: result, servingGrams: amount.customGrams, entryId: "2", date: "20260115", mode: .dash, now: clock).items[0]
    #expect(item.macros.kcal == kcal)
}

// The macros of an item cover all its servings, but its quantity is for one.
@Test func recentSearchCountsEveryServing() throws {
    let bar = FatSecretServing(servingId: "1", description: "1 bar", metricAmount: 45, metricUnit: "g", macros: Macros(kcal: 190, protein: 10, fat: 7, carbs: 21))
    let result = try recent(qty: 45, unit: "g", servings: 2, macros: Macros(kcal: 380, protein: 20, fat: 14, carbs: 42), fsServings: [bar])
    let amount = EntryBuilders.Amount(result)
    #expect(amount.customGrams == 90 && result.macrosPer100g?.kcal == 422)
}

@Test func recentSearchKeepsAServingWithoutAWeightUnit() throws {
    let cup = FatSecretServing(servingId: "1", description: "1 cup", metricAmount: 240, metricUnit: "ml", macros: Macros(kcal: 120, protein: 8, fat: 5, carbs: 12))
    let result = try recent(qty: 240, unit: "ml", macros: cup.macros, fsServings: [cup])
    #expect(EntryBuilders.Amount(result).servingId == "1")
}

private func recent(qty: Double, unit: String, servings: Double? = nil, macros: Macros, fsServings: [FatSecretServing]) throws -> DatabaseSearchResult {
    var entry = logged("A", qty: qty)
    (entry.items[0].unit, entry.items[0].servings, entry.items[0].macros) = (unit, servings, macros)
    entry.items[0].fsServings = fsServings
    return try #require(EntryBuilders.recentSearches(in: [entry], clearedAt: nil).first)
}
