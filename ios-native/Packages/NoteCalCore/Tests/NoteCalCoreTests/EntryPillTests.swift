import Foundation
import Testing
@testable import NoteCalCore

struct EntryPillTests {
    private func entry(_ id: String, _ text: String, _ status: EntryStatus = .ok, kcal: Double? = 70, reason: Entry.ErrorReason? = nil,
                       water: Double? = nil) -> Entry {
        let items = [FoodItem(id: "", entryId: id, label: text, qty: 1, unit: "g", source: .ai, sourceId: "",
                              macros: Macros(kcal: 0, protein: 0, fat: 0, carbs: 0, water: water), confidence: 0.5)]
        return Entry(id: id, date: "20260115", rawText: text, inlineKcal: kcal, status: status, errorReason: reason, items: items,
                     createdAt: .now, updatedAt: .now)
    }

    private func content(_ entry: Entry, isOnline: Bool = true) -> EntryPill.Content? {
        EntryPill.pills(for: entry.rawText, entries: [entry], mode: .freeform, isOnline: isOnline).first?.content
    }

    @Test func linesMatchTheirEntriesInOrder() {
        let entries = [entry("1", "egg"), entry("2", "egg "), entry("3", "toast"), entry("4", "gone")]
        let pills = EntryPill.pills(for: "🥚\negg\n\n  toast\negg\negg", entries: entries, mode: .freeform, isOnline: true)
        #expect(pills.map(\.id) == ["1", "3", "2"] && pills.map(\.offset) == [3, 8, 16])
    }

    @Test func dashModeSkipsPlainLines() {
        let pills = EntryPill.pills(for: "egg\n- egg", entries: [entry("1", "egg"), entry("2", "- egg")], mode: .dash, isOnline: true)
        #expect(pills.map(\.id) == ["2"])
    }

    @Test func resolvedText() {
        #expect(content(entry("1", "egg", kcal: 70.4)) == .resolved(calories: "70 cal", water: nil))
        #expect(content(entry("1", "water", kcal: 0, water: 250)) == .resolved(calories: nil, water: "250ml"))
        #expect(content(entry("1", "soup", kcal: 1234567, water: 1500)) == .resolved(calories: "1.2M cal", water: "1.5L"))
        #expect(content(entry("1", "egg", kcal: nil)) == nil)
    }

    @Test func unresolvedText() {
        #expect(content(entry("1", "egg", .pending)) == .calculating)
        #expect(content(entry("1", "egg", .pending), isOnline: false) == .queued)
        #expect(content(entry("1", "egg", .error, reason: .rate_limit)) == .failed("limit reached"))
        #expect(content(entry("1", "egg", .error, reason: .entitlement_required)) == .failed("upgrade required"))
        #expect(content(entry("1", "egg", .error)) == .failed("error"))
    }
}
