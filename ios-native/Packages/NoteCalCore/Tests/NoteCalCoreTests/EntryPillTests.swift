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

    private func content(_ entry: Entry, isOnline: Bool = true, offersTrial: Bool = false) -> EntryPill.Content? {
        EntryPill.pills(for: entry.rawText, entries: [entry], isOnline: isOnline, offersTrial: offersTrial).first?.content
    }

    @Test func linesMatchTheirEntriesInOrder() {
        let entries = [entry("1", "egg"), entry("2", "egg "), entry("3", "toast"), entry("4", "gone")]
        let pills = EntryPill.pills(for: "🥚\negg\n\n  toast\negg\negg", entries: entries, isOnline: true)
        #expect(pills.map(\.id) == ["1", "3", "2"] && pills.map(\.offset) == [3, 8, 16])
    }

    @Test func onlyFinishedEntriesHaveAName() {
        for status in [EntryStatus.ok, .pending, .error] {
            var long = entry("1", "2 eggs n toast", status)
            long.mealName = "Eggs and toast"
            #expect(EntryPill.pills(for: long.rawText, entries: [long], isOnline: true).first?.name == (status == .ok ? "Eggs and toast" : nil))
        }
    }

    @Test func onlyFinishedEntriesLoseTheirFiller() {
        for (status, food) in [(EntryStatus.ok, "2 eggs"), (.pending, nil), (.error, nil)] {
            let typed = entry("1", "- i had 2 eggs", status)
            #expect(EntryPill.pills(for: typed.rawText, entries: [typed], isOnline: true).first?.withoutFiller == food)
        }
    }

    @Test func resolvedText() {
        #expect(content(entry("1", "egg", kcal: 70.4)) == .calories("70 cal"))
        #expect(content(entry("1", "water", kcal: 0, water: 250)) == .water("250ml"))
        #expect(content(entry("1", "soup", kcal: 1234567, water: 1500)) == .calories("1.2M cal"))
        #expect(content(entry("1", "egg", kcal: nil)) == nil)
    }

    @Test func unresolvedText() {
        #expect(content(entry("1", "egg", .pending)) == .calculating)
        #expect(content(entry("1", "egg", .pending), isOnline: false) == .queued)
        #expect(content(entry("1", "egg", .error, reason: .rate_limit)) == .failed)
        #expect(content(entry("1", "egg", .error, reason: .connection_lost)) == .failed)
        #expect(content(entry("1", "egg", .error, reason: .connection_lost), isOnline: false) == .queued)
        #expect(content(entry("1", "egg", .error)) == .failed)
    }

    @Test func aBlockedLineOffersTheTrialOnlyWhenItIsAvailable() {
        let blocked = entry("1", "egg", .error, reason: .entitlement_required)
        #expect(content(blocked, offersTrial: true) == .blocked("Try free"))
        #expect(content(blocked, offersTrial: false) == .blocked("Upgrade"))
        #expect(content(blocked, isOnline: false, offersTrial: true) == .blocked("Try free"))
    }
}
