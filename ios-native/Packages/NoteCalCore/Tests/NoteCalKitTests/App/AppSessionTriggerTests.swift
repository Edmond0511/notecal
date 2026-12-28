import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@MainActor @Suite(.stopsSessions) struct AppSessionTriggerTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    /// A session with one pending entry, one unsynced document, one local photo and one new Health weight, all added after the launch.
    private func launchThenAddWork() async throws -> AppSession {
        await fixture.remote.setLatest(.now)
        let session = try await fixture.launch(as: userA)
        let container = try #require(session.container)
        try saveEntry("1", "egg", in: container)
        try saveDocument("offline edit", in: container)
        try await session.services?.pusher.markDirty(table: .documents, id: "20260115")
        try fixture.saveWeight("w", photos: [fixture.photoStore.save(jpeg: Data([1]))], in: container)
        try await session.services?.photos.queueUploads(weightID: "w")
        try fixture.enableHealth(for: userA)
        await fixture.health.setSamples([HealthWeightSample(uuid: "H", externalUUID: nil, weightKg: 70, date: .now)])
        await fixture.resolver.open()
        return session
    }

    private func expectCaughtUp(_ session: AppSession) async throws {
        let container = try #require(session.container)
        try await eventually { try storedEntry("1", in: container).status == .ok }
        try await eventually { try Set(fixture.state(userA).dirty.weight_entries) == ["w", "health-H"] }
        #expect(await fixture.photos.uploads.count == 1)
        #expect(await fixture.remote.upserts.contains { $0.table == .documents })
        #expect(try fixture.state(userA).dirty.documents.isEmpty)
        #expect(await fixture.remote.fetches[.documents] != .some(nil), "pulled again, only newer rows")
    }

    @Test func foregroundCatchesUpAndRefreshesTheSubscription() async throws {
        let session = try await launchThenAddWork()
        fixture.log.events = []
        await session.foregrounded()
        #expect(fixture.log.events.contains("customerInfo"))
        try await expectCaughtUp(session)
    }

    @Test func overlappingTriggersShareOneFullSync() async throws {
        let session = try await fixture.launch(as: userA)
        await fixture.remote.duringFetch { [clock = fixture.clock] in await clock.sleep(.zero) }
        let first = Task { await session.foregrounded() }
        try await eventually { await fixture.clock.requested.count == 6 }
        await session.reconnected()
        #expect(await fixture.clock.requested.count == 6)
        await fixture.clock.release(after: 6)
        await first.value
        #expect(await fixture.clock.requested.count == 6)
    }

    @Test func foregroundWhileOfflineWaits() async throws {
        let session = try await launchThenAddWork()
        fixture.network.continuation.yield(false)
        try await eventually { !session.isOnline }
        await session.foregrounded()
        #expect(await fixture.remote.upserts.isEmpty)
        #expect(await fixture.photos.uploads.isEmpty)
        #expect(await fixture.resolver.texts.isEmpty)
    }

    @Test func reconnectCatchesUpAfterTheDelay() async throws {
        let session = try await launchThenAddWork()
        fixture.network.continuation.yield(false)
        fixture.network.continuation.yield(true)
        try await eventually { await !fixture.clock.requested.isEmpty }
        #expect(await fixture.clock.requested == [.seconds(2)])
        #expect(await fixture.photos.uploads.isEmpty)
        await fixture.clock.release(after: 1)
        try await expectCaughtUp(session)
    }

    @Test func reconnectRetriesALookupThatLostItsConnection() async throws {
        await fixture.resolver.open()
        await fixture.resolver.fail(.connectionLost)
        let session = try await fixture.launch(as: userA)
        let container = try #require(session.container)
        try saveEntry("1", "egg", in: container)
        try saveEntry("2", "toast", .error, in: container)
        await session.foregrounded()
        try await eventually { try storedEntry("1", in: container).errorReason == .connection_lost }
        await fixture.resolver.fail(nil)
        for isOnline in [false, true] { fixture.network.continuation.yield(isOnline) }
        try await eventually { await !fixture.clock.requested.isEmpty }
        await fixture.clock.release(after: 1)
        try await eventually { try storedEntry("1", in: container).status == .ok }
        #expect(try storedEntry("2", in: container).status == .error)
    }

    @Test func droppingOfflineAgainCancelsTheReconnect() async throws {
        let session = try await launchThenAddWork()
        for isOnline in [false, true] { fixture.network.continuation.yield(isOnline) }
        try await eventually { await !fixture.clock.requested.isEmpty }
        fixture.network.continuation.yield(false)
        try await eventually { !session.isOnline }
        await fixture.clock.release(after: 1)
        for _ in 0..<100 { await Task.yield() }
        #expect(await fixture.photos.uploads.isEmpty)
        #expect(await fixture.resolver.texts.isEmpty)
    }

    @Test func firstOnlineStateIsNotAReconnect() async throws {
        let session = try await fixture.launch(as: userA)
        fixture.network.continuation.yield(true)
        for _ in 0..<100 { await Task.yield() }
        #expect(await fixture.clock.requested.isEmpty)
        #expect(session.isOnline)
    }
}
