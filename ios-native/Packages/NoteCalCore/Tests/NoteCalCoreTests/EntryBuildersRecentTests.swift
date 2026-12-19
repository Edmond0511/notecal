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
