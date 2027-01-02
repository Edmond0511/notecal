import Foundation
import NoteCalCore
import Supabase
import SwiftData
import Testing
@testable import NoteCalKit

/// Counts like nutrition-resolve: a claim when the request arrives, and a refund when it is not a success.
actor FakeFreeEntriesServer: NutritionResolving {
    private var used: [String: Int]
    private var isPro = false
    private var limit = 10
    private var refusesAll = false
    private var holds = false
    private var held: [String: CheckedContinuation<Void, Never>] = [:]
    private(set) var texts: [String] = []
    private(set) var statusReads = 0

    init(used: [String: Int] = [:]) { self.used = used }

    func becomePro() { isPro = true }
    func raiseLimit(to limit: Int, refusesAll: Bool = false) { (self.limit, self.refusesAll) = (limit, refusesAll) }
    func holdAnswers() { holds = true }
    func answerAll() {
        holds = false
        held.keys.forEach(answer)
    }
    func answer(_ text: String) { held.removeValue(forKey: text)?.resume() }

    func status(of user: User?) throws -> FreeEntries {
        statusReads += 1
        guard let user else { throw URLError(.userAuthenticationRequired) }
        return FreeEntries(used: used[user.id.uuidString.lowercased()] ?? 0, limit: limit)
    }

    func resolve(text: String) async throws -> NutritionResolveResponse {
        texts.append(text)
        var response = NutritionResolveResponse.fixture()
        if isPro { return response }
        var count = FreeEntries(used: used[userA] ?? 0, limit: limit)
        guard count.remaining > 0, !refusesAll else { throw NutritionAPIError.entitlementRequired(reason: "free_entries_used", freeEntries: count) }
        count.used += 1
        used[userA] = count.used
        if holds { await withCheckedContinuation { held[text] = $0 } }
        if text == "broken" || text == "not food" { used[userA]! -= 1 }
        if text == "broken" { throw NutritionAPIError.serviceUnavailable }
        if text == "not food" { response.errors = ["no food"] } else { response.freeEntries = count }
        return response
    }
}

@MainActor @Suite(.stopsSessions) struct FreeEntriesTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    private func launch(used: [String: Int] = [:]) async throws -> (AppSession, EntryStore, FakeFreeEntriesServer) {
        let server = FakeFreeEntriesServer(used: used)
        fixture.server = server
        let session = try await fixture.launch(as: userA)
        return (session, try #require(EntryStore(session: session)), server)
    }

    private func settled(_ session: AppSession) async throws -> [Entry] {
        let container = try #require(session.container)
        func entries() throws -> [Entry] {
            try ModelContext(container).fetch(FetchDescriptor<FoodEntryRecord>(sortBy: [SortDescriptor(\.createdAt)])).map(\.value)
        }
        try await eventually { try entries().allSatisfy { $0.status != .pending } }
        return try entries()
    }

    @Test func theEleventhEntryNeedsPro() async throws {
        let (session, store, server) = try await launch()
        #expect(session.freeEntries?.status == FreeEntries(used: 0, limit: 10))
        var note = ""
        for number in 1...11 {
            note += "food \(number)\n"
            try await store.applyDocument(date: "20260115", content: note)
            _ = try await settled(session)
        }
        let entries = try await settled(session)
        #expect(entries.prefix(10).allSatisfy { $0.status == .ok })
        #expect(entries.last?.errorReason == .entitlement_required && !session.canUseAI)
        #expect(await server.texts.count == 10)
    }

    @Test func aProUpgradeRetriesTheLinesOverTheLimit() async throws {
        let (session, store, server) = try await launch(used: [userA: 9])
        try await store.applyDocument(date: "20260115", content: "a\nb\nc")
        let entries = try await settled(session)
        #expect(entries.filter { $0.status == .ok }.count == 1)
        #expect(entries.filter { $0.errorReason == .entitlement_required }.count == 2)
        #expect(session.freeEntries?.status?.remaining == 0)

        await server.becomePro()
        session.subscriptions?.onProBecameTrue?()
        try await eventually { try await settled(session).allSatisfy { $0.status == .ok } }
    }

    @Test func aFailedLookupKeepsTheCount() async throws {
        let (session, store, _) = try await launch(used: [userA: 4])
        try await store.applyDocument(date: "20260115", content: "broken")
        #expect(try await settled(session).map(\.errorReason) == [.unknown])
        #expect(session.freeEntries?.status?.used == 4)
    }

    /// Claims for `texts` in order, then answers in the order of `answers`.
    private func overlap(_ texts: [String], answers: [String], used: Int) async throws -> AppSession {
        let (session, store, server) = try await launch(used: [userA: used])
        await server.holdAnswers()
        for count in 1...texts.count {
            try await store.applyDocument(date: "20260115", content: texts.prefix(count).joined(separator: "\n"))
            try await eventually { await server.texts.count == count }
        }
        let queue = try #require(session.services?.queue)
        for text in answers {
            let id = try #require(try session.container?.mainContext.fetch(FetchDescriptor<FoodEntryRecord>()).first { $0.rawText == text }).id
            await server.answer(text)
            try await eventually { await !queue.contains(entryId: id) }
        }
        return session
    }

    @Test(arguments: [["a", "b"], ["b", "a"]]) func theHigherCountWins(answers: [String]) async throws {
        let session = try await overlap(["a", "b"], answers: answers, used: 7)
        #expect(session.freeEntries?.status?.used == 9)
    }

    @Test(arguments: ["broken", "not food"], [true, false]) func aRefundAtTheLimitLeavesOneEntry(refunded: String, comesFirst: Bool) async throws {
        let session = try await overlap([refunded, "egg"], answers: comesFirst ? [refunded, "egg"] : ["egg", refunded], used: 8)
        try await eventually { session.freeEntries?.status?.used == 9 }
        #expect(session.canUseAI)
    }

    @Test(arguments: [["broken", "egg"], ["egg", "broken"]]) func aRefundAnswersTheRefusedLine(answers: [String]) async throws {
        let session = try await overlap(["broken", "egg", "good"], answers: answers, used: 8)
        await fixture.server?.answerAll()
        try await eventually { try await settled(session).map(\.status) == [.error, .ok, .ok] }
        #expect(await fixture.server?.texts == ["broken", "egg", "good", "good"])
        #expect(try await settled(session)[0].errorReason == .unknown)
    }

    @Test func nothingIsRetriedWithNoneLeft() async throws {
        let session = try await overlap(["a", "b", "c"], answers: ["a", "b"], used: 8)
        await session.foregrounded()
        #expect(try await settled(session).map(\.errorReason) == [nil, nil, .entitlement_required])
        #expect(await fixture.server?.texts == ["a", "b", "c"])
    }

    @Test(arguments: [true, false]) func aRaisedLimitRetriesTheOldestLineOnce(refusesAll: Bool) async throws {
        let (session, store, server) = try await launch(used: [userA: 10])
        try await store.applyDocument(date: "20260115", content: "old")
        try await store.applyDocument(date: "20260116", content: "new")
        await server.raiseLimit(to: 11, refusesAll: refusesAll)
        await session.foregrounded()
        try await eventually { await server.texts.count == (refusesAll ? 2 : 1) }
        for _ in 0..<200 { await Task.yield() }
        #expect(try await settled(session).map(\.status) == [refusesAll ? .error : .ok, .error])
        #expect(await server.texts == (refusesAll ? ["old", "new"] : ["old"]))
    }

    @Test func linesFromBeforeTheFreeEntriesAreNotRetried() async throws {
        try saveEntry("1", "egg", .error, reason: .entitlement_required, in: fixture.stores.open(userA))
        let (session, _, server) = try await launch()
        await session.foregrounded()
        #expect(await server.texts.isEmpty)
    }

    @Test func aCachedAnswerDoesNotReadTheCount() async throws {
        let (session, store, server) = try await launch()
        try await store.applyDocument(date: "20260115", content: "egg")
        _ = try await settled(session)
        let reads = await server.statusReads
        try await store.applyDocument(date: "20260116", content: "egg")
        #expect(try await settled(session).count == 2)
        #expect(await server.texts == ["egg"])
        #expect(await server.statusReads == reads)
    }

    @Test func undoingAnEditWithNoneLeftBringsTheAnswerBack() async throws {
        let (session, store, server) = try await launch(used: [userA: 9])
        try await store.applyDocument(date: "20260115", content: "egg")
        #expect(try await settled(session).map(\.status) == [.ok])
        try await store.applyDocument(date: "20260115", content: "egg sandwich")
        #expect(try await settled(session).map(\.errorReason) == [.entitlement_required])
        try await store.applyDocument(date: "20260115", content: "egg")
        #expect(try await settled(session).map(\.status) == [.ok])
        #expect(await server.texts == ["egg"])
    }

    @Test func eachUserSeesOnlyTheirOwnCount() async throws {
        let (session, _, _) = try await launch(used: [userA: 10, userB: 2])
        let old = try #require(session.freeEntries)
        fixture.auth.currentUser = AppSessionFixture.user(userB)
        await old.refresh()
        #expect(old.status?.used == 10, "the answer was for another user")

        try await session.didSignIn(AppSessionFixture.user(userB))
        #expect(session.freeEntries?.status?.used == 2 && session.canUseAI)
        try await session.signOut()
        #expect(session.freeEntries == nil)
    }

    @Test func theLastCountIsKeptForOfflineUse() async throws {
        _ = try await launch(used: [userA: 10])
        fixture.server = nil
        let session = try await fixture.launch(as: userA)
        #expect(session.freeEntries?.status?.used == 10 && !session.canUseAI)
    }

    @Test func anUnknownCountLetsTheServerDecide() async throws {
        let session = try await fixture.launch(as: userA)
        #expect(session.freeEntries?.status == nil && session.canUseAI)
        try await EntryStore(session: session)?.applyDocument(date: "20260115", content: "egg")
        try await eventually { await fixture.resolver.texts == ["egg"] }
    }

    @Test func refreshSaysWhetherTheServerAnswered() async throws {
        let suite = "FreeEntriesTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var answer: Result<FreeEntries?, any Error> = .failure(URLError(.notConnectedToInternet))
        let store = FreeEntriesStore(defaults: defaults) { try answer.get() }
        store.update(FreeEntries(used: 10, limit: 10))
        #expect(await !store.refresh() && store.status?.remaining == 0)
        answer = .success(nil)
        #expect(await !store.refresh())
        answer = .success(FreeEntries(used: 9, limit: 10))
        #expect(await store.refresh() && store.status?.remaining == 1)
    }

    @Test func foregroundRefreshesTheCount() async throws {
        let (session, _, server) = try await launch()
        _ = try await server.resolve(text: "on another phone")
        await session.foregrounded()
        #expect(session.freeEntries?.status?.used == 1)
    }
}

extension NutritionAPITests {
    @Test func statusReadsTheOnlyRow() async throws {
        let api = FreeEntriesAPI(client: stubClient(.http(200, #"[{"used":3,"entry_limit":10}]"#)))
        #expect(try await api.status() == FreeEntries(used: 3, limit: 10))
        #expect(StubURLProtocol.lastRequest?.url?.path() == "/rest/v1/rpc/free_entries_status")
    }
}
