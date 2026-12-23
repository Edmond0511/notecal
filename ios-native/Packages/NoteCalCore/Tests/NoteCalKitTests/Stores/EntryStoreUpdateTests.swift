import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let day = "20260115"

@MainActor @Suite(.stopsSessions) struct EntryStoreUpdateTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    private func launch(isPro: Bool = true) async throws -> (AppSession, EntryStore) {
        fixture.proUserID = isPro ? userA : nil
        let session = try await fixture.launch(as: userA)
        try await eventually { session.subscriptions?.isPro == isPro }
        return (session, try #require(EntryStore(session: session)))
    }

    private func entries(_ session: AppSession) throws -> [Entry] {
        try ModelContext(#require(session.container)).fetch(FetchDescriptor<FoodEntryRecord>(sortBy: [SortDescriptor(\.createdAt)])).map(\.value)
    }

    @Test(arguments: ["egg", "250ml water"]) func editReplacesTheRequest(original: String) async throws {
        let (session, store) = try await launch()
        try await store.applyDocument(date: day, content: original)
        let id = try #require(try entries(session).first).id
        try await store.updateEntry(id: id, rawText: "toast")
        #expect(try entries(session).first?.status == .pending && entries(session).first?.mealName == nil)
        await fixture.resolver.open()
        try await eventually { try entries(session).first?.status == .ok }
        #expect(try entries(session).first?.rawText == "toast" && fixture.state(userA).dirty.food_entries == [id])
        #expect(await fixture.resolver.texts.last == "toast")
    }

    @Test func editWithoutFoodIsAnError() async throws {
        let (session, store) = try await launch()
        try await store.applyDocument(date: day, content: "250ml water")
        let id = try #require(try entries(session).first).id
        try await store.updateEntry(id: id, rawText: " ")
        let entry = try #require(try entries(session).first)
        #expect(entry.status == .error && entry.items.isEmpty && entry.inlineKcal == nil)
    }

    @Test func retryResolvesAFailedEntry() async throws {
        let (session, store) = try await launch()
        await fixture.resolver.open()
        await fixture.resolver.fail(.serviceUnavailable)
        try await store.applyDocument(date: day, content: "egg")
        try await eventually { try entries(session).first?.errorReason == .unknown }
        await fixture.resolver.fail(nil)
        let id = try #require(try entries(session).first).id
        try await eventually {
            try await store.retry(id: id)
            return try entries(session).first?.status == .ok
        }
    }

    @Test func freeCapBlocksNewEntriesButNotWater() async throws {
        let (session, store) = try await launch(isPro: false)
        try await store.applyDocument(date: day, content: "a\nb\n250ml water\nc\nd")
        let stored = try entries(session)
        #expect(stored.map(\.status) == [.pending, .pending, .ok, .pending, .error])
        #expect(stored[4].errorReason == .entitlement_required && session.freeCalls.used(userId: userA) == 3)
        try await store.retry(id: stored[4].id)
        #expect(try entries(session)[4].status == .error)
    }

    @Test func offlineEntriesWaitWithoutUsingAFreeCall() async throws {
        let (session, store) = try await launch(isPro: false)
        fixture.network.continuation.yield(false)
        try await eventually { !session.isOnline }
        try await store.applyDocument(date: day, content: "egg")
        let entry = try #require(try entries(session).first)
        #expect(await session.services?.queue.contains(entryId: entry.id) == false)
        #expect(entry.status == .pending && session.freeCalls.used(userId: userA) == 0)
    }
}
