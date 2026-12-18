import Foundation
import Testing
@testable import NoteCalCore

struct DailyTotalsTests {
    func entry(_ date: DayKey, _ status: EntryStatus, kcal: Double?, macros: [Macros]) -> Entry {
        let items = macros.enumerated().map { index, m in
            FoodItem(id: "\(index)", entryId: "e", label: "x", qty: 1, unit: "g", source: .ai, sourceId: "", macros: m, confidence: 1)
        }
        return Entry(id: "e", date: date, rawText: "x", inlineKcal: kcal, status: status, items: items,
                     createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0))
    }

    @Test func sumsOnlyOkEntriesForTheDay() {
        let full = Macros(kcal: 999, protein: 10, fat: 5, carbs: 20, fiber: 2, sugar: 3, sodium: 100, potassium: 200, water: 50)
        let bare = Macros(kcal: 999, protein: 1, fat: 1, carbs: 1)
        let entries = [
            entry("20261218", .ok, kcal: 300, macros: [full, bare]),
            entry("20261218", .ok, kcal: nil, macros: [bare]),
            entry("20261218", .pending, kcal: 500, macros: [full]),
            entry("20261218", .error, kcal: 500, macros: [full]),
            entry("20261217", .ok, kcal: 500, macros: [full]),
        ]
        let totals = DailyTotals.compute(for: "20261218", entries: entries)
        #expect(totals == Macros(kcal: 300, protein: 12, fat: 7, carbs: 22, fiber: 2, sugar: 3, sodium: 100, potassium: 200, water: 50))
    }

    @Test func emptyDayIsAllZero() {
        #expect(DailyTotals.compute(for: "20261218", entries: []) ==
                Macros(kcal: 0, protein: 0, fat: 0, carbs: 0, fiber: 0, sugar: 0, sodium: 0, potassium: 0, water: 0))
    }
}
