import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let date = Date(timeIntervalSince1970: 1_768_465_800)

private actor Gate {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    func wait() async { if !isOpen { await withCheckedContinuation { waiting.append($0) } } }
    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

@MainActor @Suite(.stopsSessions) struct BlockedEntriesAfterSyncTests {
    private let fixture: AppSessionFixture

    init() async throws {
        fixture = await AppSessionFixture()
        await fixture.remote.setSession(.success(userA))
        try await serve("egg")
    }

    private func serve(_ text: String) async throws {
        let entry = Entry(id: "1", date: "20260115", rawText: text, status: .error, items: [], createdAt: date, updatedAt: date)
        await fixture.remote.serve([try FoodEntryRow(entry, userID: userA)], from: .foodEntries)
    }

    private func launch(used: Int = 10) async throws -> AppSession {
        fixture.server = FakeFreeEntriesServer(used: [userA: used])
        return try await fixture.launch(as: userA)
    }

    private func entry(_ session: AppSession) throws -> Entry { try storedEntry("1", in: #require(session.container)) }

    private func staysUnexplained(_ session: AppSession) async throws {
        for _ in 0..<200 { await Task.yield() }
        #expect(try entry(session).errorReason == nil)
    }

    @Test func aPulledFailureIsBlockedWithoutCountingAsAChange() async throws {
        let session = try await launch()
        try await eventually { try entry(session).errorReason == .entitlement_required }
        #expect(try entry(session).updatedAt == date)
        #expect(try fixture.state(userA).dirty == DirtySet())
        #expect(await fixture.remote.upserts.isEmpty)
    }

    @Test func aPurchaseLooksItUp() async throws {
        let session = try await launch()
        try await eventually { try entry(session).errorReason == .entitlement_required }
        await fixture.server?.becomePro()
        session.subscriptions?.onProBecameTrue?()
        try await eventually { try entry(session).status == .ok }
    }

    @Test(arguments: [true, false]) func theCountAndTheSyncCanFinishInAnyOrder(countIsLast: Bool) async throws {
        let gate = Gate()
        if countIsLast { fixture.beforeCount = { await gate.wait() } } else { await fixture.remote.duringFetch { await gate.wait() } }
        fixture.server = FakeFreeEntriesServer(used: [userA: 10])
        fixture.auth.currentUser = AppSessionFixture.user(userA)
        let session = fixture.makeSession()
        let launch = Task { try await session.launch() }
        if countIsLast {
            try await eventually { session.firstSyncDone }
            try await staysUnexplained(session)
        } else {
            try await eventually { session.freeEntries?.status != nil }
        }
        await gate.open()
        try await launch.value
        try await eventually { try entry(session).errorReason == .entitlement_required }
    }

    @Test func itWaitsForTheProStatus() async throws {
        let gate = Gate()
        fixture.beforeLogIn = { await gate.wait() }
        let session = try await launch()
        try await staysUnexplained(session)
        await gate.open()
        try await eventually { try entry(session).errorReason == .entitlement_required }
    }

    @Test func aFailedProCheckChangesNothing() async throws {
        fixture.beforeLogIn = { throw URLError(.notConnectedToInternet) }
        try await staysUnexplained(launch())
    }

    @Test func aFailedCountChangesNothing() async throws {
        await fixture.remote.serve([], from: .foodEntries)
        _ = try await launch()
        fixture.server = nil
        try await serve("egg")
        let session = try await fixture.launch(as: userA)
        #expect(session.freeEntries?.status?.remaining == 0)
        try await staysUnexplained(session)
    }

    @Test func proUsersKeepTheRetry() async throws {
        fixture.proUserID = userA
        try await staysUnexplained(launch())
    }

    @Test func usersWithEntriesLeftKeepTheRetry() async throws {
        try await staysUnexplained(launch(used: 9))
    }

    @Test func aBlankLineIsLeftAlone() async throws {
        try await serve(" ")
        try await staysUnexplained(launch())
    }

    @Test(arguments: [Entry.ErrorReason.rate_limit, .minute_limit, .unknown]) func aKnownReasonIsKept(reason: Entry.ErrorReason) async throws {
        try saveEntry("1", "egg", .error, reason: reason, in: fixture.stores.open(userA))
        let session = try await launch()
        for _ in 0..<200 { await Task.yield() }
        #expect(try entry(session).errorReason == reason)
    }

    @Test func aFailedAnswerKeepsItsRetryOnceTheEntriesRunOut() async throws {
        await fixture.remote.serve([], from: .foodEntries)
        let session = try await launch(used: 9)
        let store = try #require(EntryStore(session: session))
        try await store.applyDocument(date: "20260115", content: "not food")
        func reasons() throws -> [Entry.ErrorReason?] {
            try ModelContext(#require(session.container)).fetch(FetchDescriptor<FoodEntryRecord>(sortBy: [SortDescriptor(\.createdAt)]))
                .filter { $0.status == .error }.map(\.errorReason)
        }
        try await eventually { try reasons().count == 1 }
        try await store.applyDocument(date: "20260115", content: "not food\negg")
        try await eventually { session.freeEntries?.status?.remaining == 0 }
        await session.foregrounded()
        #expect(try reasons() == [.unknown])
    }
}
