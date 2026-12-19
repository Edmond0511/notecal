import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let day = "20260115"
private let longAgo = Date(timeIntervalSince1970: 1_700_000_000)

@MainActor @Suite(.stopsSessions) struct LibraryStoreTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    private func launch(mode: EntryMode = .dash) async throws -> (AppSession, LibraryStore) {
        // A failing push keeps the dirty mark, however long the test takes.
        await fixture.remote.fail(with: URLError(.notConnectedToInternet))
        let session = try await fixture.launch(as: userA)
        let defaults = fixture.stores.defaults(for: userA)
        var settings = try AppSettings.load(from: defaults)
        settings.entryMode = mode
        try settings.save(to: defaults)
        return (session, try #require(LibraryStore(session: session)))
    }

    private func all<Record: PersistentModel>(_ session: AppSession, by key: KeyPath<Record, String> & Sendable) throws -> [Record] {
        try ModelContext(#require(session.container)).fetch(FetchDescriptor<Record>(sortBy: [SortDescriptor(key)]))
    }

    private func saved(_ session: AppSession) throws -> [SavedEntry] { try all(session, by: \SavedEntryRecord.id).map(\.value) }
    private func meals(_ session: AppSession) throws -> [CustomMeal] { try all(session, by: \CustomMealRecord.id).map(\.value) }
    private func entries(_ session: AppSession) throws -> [Entry] { try all(session, by: \FoodEntryRecord.id).map(\.value) }
    private func note(_ session: AppSession) throws -> String? { try all(session, by: \DocumentRecord.date).first?.content }
    private var dirty: DirtySet { get throws { try fixture.state(userA).dirty } }

    private func entry(_ rawText: String, status: EntryStatus = .ok) -> Entry {
        let item = FoodItem(id: "item", entryId: "e", label: "Egg", qty: 1, unit: "large", source: .ai, sourceId: "",
                            macros: Macros(kcal: 70, protein: 6, fat: 5, carbs: 1), confidence: 0.9)
        return Entry(id: "e", date: day, rawText: rawText, inlineKcal: 70, status: status, items: [item], createdAt: longAgo, updatedAt: longAgo)
    }

    private func insertSaved(_ id: String, _ rawText: String, createdAt: Date = longAgo, in session: AppSession) throws {
        let context = ModelContext(try #require(session.container))
        let items = entry(rawText).items
        context.insert(SavedEntryRecord(SavedEntry(id: id, rawText: rawText, items: items, totalKcal: 70, createdAt: createdAt,
                                                   lastUsedAt: longAgo, usageCount: 1)))
        try context.save()
    }

    private func ingredient(_ id: String, kcal: Double, fiber: Double? = nil) -> CustomMealItem {
        CustomMealItem(id: id, label: id, source: .fs, sourceId: "1", servingGrams: 50,
                       macros: Macros(kcal: kcal, protein: 1.5, fat: 2, carbs: 3, fiber: fiber))
    }

    @Test func needsAnOpenUserStore() {
        #expect(LibraryStore(session: fixture.makeSession()) == nil)
    }

    @Test func saveEntryStoresATemplateOnce() async throws {
        let (session, store) = try await launch()
        try await store.saveEntry(entry("- Egg"))
        let first = try #require(saved(session).first)
        #expect(first.rawText == "- Egg" && first.totalKcal == 70 && first.usageCount == 1 && first.items.map(\.entryId) == [""])
        #expect(try dirty.saved_entries == [first.id])

        try await store.saveEntry(entry(" - EGG "))
        let again = try saved(session)
        #expect(again.count == 1 && again[0].usageCount == 2 && again[0].rawText == "- Egg" && again[0].lastUsedAt > first.lastUsedAt)
        #expect(try store.savedEntry(matching: "- egg\n")?.id == first.id && store.savedEntry(matching: "egg") == nil)
    }

    @Test func saveEntrySkipsUnresolvedEntries() async throws {
        let (session, store) = try await launch()
        try await store.saveEntry(entry("- egg", status: .pending))
        try await store.saveEntry(Entry(id: "e", date: day, rawText: "- egg", status: .ok, items: [], createdAt: .now, updatedAt: .now))
        #expect(try saved(session).isEmpty && dirty.saved_entries.isEmpty)
    }

    @Test func deletesPushTombstones() async throws {
        let (session, store) = try await launch()
        try insertSaved("s", "- egg", in: session)
        try await store.deleteSavedEntry(id: "s")
        try await store.deleteSavedEntry(id: "gone")
        #expect(try saved(session).isEmpty)
        #expect(await fixture.remote.tombstones == [.savedEntries: ["id": "s"]])

        try await store.addMeal(name: "Bowl", items: [ingredient("a", kcal: 100)])
        let id = try #require(meals(session).first).id
        try await store.deleteMeal(id: id)
        try await store.deleteMeal(id: "gone")
        #expect(try meals(session).isEmpty && !dirty.custom_meals.contains(id))
        #expect(await fixture.remote.tombstones[.customMeals] == ["id": id])
    }

    @Test func usingSavedEntriesAddsThemInSavedOrder() async throws {
        let (session, store) = try await launch()
        try insertSaved("b", "- toast", createdAt: longAgo + 1, in: session)
        try insertSaved("a", "- milk", createdAt: longAgo + 2, in: session)
        try insertSaved("c", "- egg", in: session)
        try insertSaved("other", "- tea", in: session)
        try await store.useSavedEntries(ids: ["a", "b", "c", "gone"], date: day)
        let added = try entries(session)
        #expect(added.map(\.rawText) == ["- egg", "- toast", "- milk"] && added.allSatisfy { $0.status == .ok && $0.inlineKcal == 70 })
        #expect(try note(session) == "- egg\n- toast\n- milk")
        #expect(try saved(session).map(\.usageCount) == [2, 2, 2, 1] && saved(session)[0].lastUsedAt > longAgo)
        #expect(try Set(dirty.saved_entries) == ["a", "b", "c"] && dirty.food_entries == added.map(\.id))
    }

    @Test(arguments: [(EntryMode.freeform, "- egg", "egg"), (.dash, "egg", "\u{2014} egg"), (.dash, "\u{2014} egg", "\u{2014} egg")])
    func usedEntriesFitTheEntryMode(mode: EntryMode, text: String, expected: String) async throws {
        let (session, store) = try await launch(mode: mode)
        try insertSaved("s", text, in: session)
        try await store.useSavedEntries(ids: ["s"], date: day)
        let id = try #require(entries(session).first).id
        #expect(try note(session) == expected)
        // The next edit of the note must not delete the entry.
        try await #require(EntryStore(session: session)).applyDocument(date: day, content: "\(expected)\n- 1l water")
        #expect(try entries(session).contains { $0.id == id && $0.rawText == expected })
    }

    @Test func addsAndUpdatesMeals() async throws {
        let (session, store) = try await launch()
        try await store.addMeal(name: "Bowl", items: [ingredient("a", kcal: 100, fiber: 4), ingredient("b", kcal: 50)])
        let meal = try #require(meals(session).first)
        #expect(meal.name == "Bowl" && meal.items.map(\.id) == ["a", "b"] && meal.usageCount == 0)
        #expect(meal.totalMacros == Macros(kcal: 150, protein: 3, fat: 4, carbs: 6))
        #expect(try dirty.custom_meals == [meal.id])

        try await store.updateMeal(id: meal.id, name: "Big bowl", items: [ingredient("b", kcal: 50)])
        try await store.updateMeal(id: "gone", name: "x", items: [])
        let updated = try #require(meals(session).first)
        #expect(try meals(session).count == 1 && updated.name == "Big bowl" && updated.totalMacros.kcal == 50)
        #expect(updated.updatedAt > meal.updatedAt && updated.createdAt == meal.createdAt && updated.lastUsedAt == meal.lastUsedAt)
    }

    @Test func usingAMealAddsItToTheDay() async throws {
        let (session, store) = try await launch()
        try await store.addMeal(name: "Bowl", items: [ingredient("a", kcal: 100)])
        let meal = try #require(meals(session).first)
        try await store.useMeal(id: meal.id, date: day)
        try await store.useMeal(id: "gone", date: day)
        let added = try entries(session)
        #expect(added.map(\.rawText) == ["\u{2014} Bowl"] && added[0].inlineKcal == 100 && added[0].items.map(\.label) == ["a"])
        #expect(try note(session) == "\u{2014} Bowl")
        let used = try #require(meals(session).first)
        #expect(used.usageCount == 1 && used.lastUsedAt > meal.lastUsedAt && used.updatedAt == meal.updatedAt)
        #expect(try dirty.custom_meals == [meal.id] && dirty.food_entries == added.map(\.id))
    }

    @Test func savedEntryLabelsDropTheDash() {
        let labels = ["- Egg", "\u{2014}  Egg", "Egg - fried", "-"].map {
            SavedEntry(id: "", rawText: $0, items: [], totalKcal: 0, createdAt: longAgo, lastUsedAt: longAgo, usageCount: 1).label
        }
        #expect(labels == ["Egg", "Egg", "Egg - fried", ""])
    }
}
