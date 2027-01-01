import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let day = "20260115"

@MainActor @Suite(.stopsSessions) struct EntryStoreTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    private func launch(isPro: Bool = true) async throws -> (AppSession, EntryStore) {
        fixture.proUserID = isPro ? userA : nil
        let session = try await fixture.launch(as: userA)
        try await fixture.queueHealthMarks(for: userA)
        try await eventually { session.subscriptions?.isPro == isPro }
        return (session, try #require(EntryStore(session: session)))
    }

    private func entries(_ session: AppSession) throws -> [Entry] {
        try ModelContext(#require(session.container)).fetch(FetchDescriptor<FoodEntryRecord>(sortBy: [SortDescriptor(\.createdAt)])).map(\.value)
    }

    private func healthState() throws -> HealthDirtyState { try HealthDirtyStore(defaults: fixture.stores.defaults(for: userA)).load() }

    @Test func needsAnOpenUserStore() {
        #expect(EntryStore(session: fixture.makeSession()) == nil)
    }

    @Test func saveDocumentUpsertsWithoutTouchingEntries() async throws {
        let (session, store) = try await launch()
        try await store.saveDocument(date: day, content: "eg")
        try await store.saveDocument(date: day, content: "egg")
        #expect(try documents(in: #require(session.container)) == ["egg"])
        #expect(try fixture.state(userA).dirty.documents == [day])
        #expect(try entries(session).isEmpty)
    }

    @Test func applyDocumentAddsResolvesAndRemovesEntries() async throws {
        let (session, store) = try await launch()
        try await store.applyDocument(date: day, content: "egg\n1l water\n ")
        var stored = try entries(session)
        #expect(stored.map(\.rawText) == ["egg", "1l water"] && stored.map(\.status) == [.pending, .ok])
        #expect(stored[1].items == [EntryParsing.waterItem(entryId: stored[1].id, amountMl: 1000)] && stored[1].inlineKcal == 0)
        #expect(try fixture.state(userA).dirty.food_entries == stored.map(\.id) && fixture.state(userA).dirty.documents == [day])
        #expect(try healthState().writes.food_entries == stored.map(\.id))

        await fixture.resolver.open()
        try await eventually { try entries(session).allSatisfy { $0.status == .ok } }
        #expect(await fixture.resolver.texts == ["egg"])

        let egg = stored[0].id
        try await store.applyDocument(date: day, content: "1l water")
        stored = try entries(session)
        #expect(stored.map(\.rawText) == ["1l water"])
        #expect(await fixture.remote.tombstones == [.foodEntries: ["id": egg]])
        #expect(try healthState().deletes.food_entries == [egg])
        #expect(try !fixture.state(userA).dirty.food_entries.contains(egg))
    }

    @Test(arguments: ["", " \n"]) func clearingANoteRemovesOnlyItsEntries(blank: String) async throws {
        let (session, store) = try await launch()
        try await store.applyDocument(date: "20260114", content: "rice")
        try await store.applyDocument(date: day, content: "egg\n1l water")
        let removed = try entries(session).filter { $0.date == day }.map(\.id)
        // Backspacing saves the shorter line before the note is empty.
        try await store.saveDocument(date: day, content: "e")
        try await store.applyDocument(date: day, content: blank)
        #expect(try entries(session).map(\.rawText) == ["rice"])
        #expect(try Set(healthState().deletes.food_entries) == Set(removed))
    }

    @Test func entriesWithoutTheirNoteSurviveABlankOne() async throws {
        let (session, store) = try await launch()
        let context = try #require(session.services).container.mainContext
        context.insert(FoodEntryRecord(Entry(id: "synced", date: day, rawText: "egg", inlineKcal: 70, status: .ok, items: [],
                                             createdAt: .now, updatedAt: .now)))
        try context.save()
        try await store.applyDocument(date: day, content: "\n")
        try await store.applyDocument(date: day, content: "")
        #expect(try entries(session).map(\.id) == ["synced"])
    }

    @Test func overlappingAppliesDoNotDuplicateEntries() async throws {
        let (session, store) = try await launch()
        async let first: Void = store.applyDocument(date: day, content: "egg")
        async let second: Void = store.applyDocument(date: day, content: "egg\ntoast")
        _ = try await (first, second)
        // Either call may run last; the entries must match the note it saved, with no duplicates.
        let note = try #require(try session.services?.container.mainContext.fetch(FetchDescriptor<DocumentRecord>()).first).content
        #expect(try entries(session).map(\.rawText).sorted() == note.split(separator: "\n").map(String.init).sorted())
    }

    @Test func deletingCancelsTheRequest() async throws {
        let (session, store) = try await launch()
        try await store.applyDocument(date: day, content: "egg")
        let id = try #require(try entries(session).first).id, queue = try #require(session.services).queue
        #expect(await queue.contains(entryId: id))
        try await store.deleteEntries(ids: [id, "unknown"])
        #expect(await !queue.contains(entryId: id))
        #expect(try entries(session).isEmpty && healthState().deletes.food_entries == [id])
    }

    @Test func loggedWaterSurvivesTheNextReconcile() async throws {
        let note = "- egg\n250ml water"
        let (session, store) = try await launch()
        try await store.applyDocument(date: day, content: "- egg")
        try await store.logWater(ml: 249.6, date: day)
        try await store.logWater(ml: 0.4, date: day)
        #expect(try documents(in: #require(session.container)) == [note])
        let before = try entries(session)
        try await store.applyDocument(date: day, content: note)
        #expect(try entries(session) == before && before.count == 2)
        let water = try #require(before.last)
        #expect(water.status == .ok && water.items.first?.macros.water == 250)
        #expect(try healthState().writes.food_entries.contains(water.id) && fixture.state(userA).dirty.food_entries.contains(water.id))
    }

    @Test func resolvedEntriesAreKeptByTheNextReconcileAndNeverLookedUp() async throws {
        let (session, store) = try await launch()
        try await store.applyDocument(date: day, content: "- egg")
        let item = EntryParsing.waterItem(entryId: "built", amountMl: 1)
        let built = Entry(id: "built", date: day, rawText: "\u{2014} Oats", inlineKcal: 150, status: .ok, items: [item],
                          createdAt: .now, updatedAt: .now)
        try await store.addResolved(built)
        #expect(try documents(in: #require(session.container)) == ["- egg\n\u{2014} Oats"])
        try await store.applyDocument(date: day, content: "- egg\n\u{2014} Oats")
        #expect(try entries(session).map(\.id).contains("built") && entries(session).count == 2)
        #expect(await !(try #require(session.services)).queue.contains(entryId: "built"))
        #expect(try healthState().writes.food_entries.contains("built") && fixture.state(userA).dirty.food_entries.contains("built"))
    }
}
