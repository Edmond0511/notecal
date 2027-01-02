import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let date = Date(timeIntervalSince1970: 1_768_465_800)

/// Holds every request until `open`.
actor GatedResolver: NutritionResolving {
    private(set) var texts: [String] = []
    private var failure: NutritionAPIError?
    private var isOpen: Bool
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(isOpen: Bool = true) { self.isOpen = isOpen }

    func fail(_ error: NutritionAPIError?) { failure = error }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }

    func resolve(text: String) async throws -> NutritionResolveResponse {
        texts.append(text)
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
        if let failure { throw failure }
        return NutritionResolveResponse(resolved: [], totals: Macros(kcal: 70, protein: 6, fat: 5, carbs: 1), mealName: "Name of \(text)")
    }
}

@MainActor func saveEntry(_ id: String, _ text: String, _ status: EntryStatus = .pending, reason: Entry.ErrorReason? = nil,
                          in container: ModelContainer) throws {
    let context = ModelContext(container)
    context.insert(FoodEntryRecord(Entry(id: id, date: "20260115", rawText: text, status: status, errorReason: reason, items: [],
                                         createdAt: date, updatedAt: date)))
    try context.save()
}

@MainActor func storedEntry(_ id: String, in container: ModelContainer) throws -> Entry {
    try #require(try ModelContext(container).fetch(FetchDescriptor<FoodEntryRecord>()).first { $0.id == id }).value
}

@MainActor func eventually(_ condition: () async throws -> Bool) async throws {
    for _ in 0..<100_000 {
        if try await condition() { return }
        await Task.yield()
    }
    Issue.record("The condition never became true")
}

@MainActor struct AppSessionPendingEntriesTests {
    private let temporary = TemporaryStores()
    private let container: ModelContainer
    private let queue: NutritionQueue
    private let resolver = GatedResolver(isOpen: false)

    init() throws {
        container = try temporary.stores.open("a")
        queue = NutritionQueue(resolver: resolver, cache: NutritionCache(defaults: temporary.stores.defaults(for: "a")),
                               isPro: { false }, reconcile: { false })
    }

    private func makePending(_ changed: @escaping (String) async -> Void = { _ in }) -> PendingEntries {
        PendingEntries(container: container, queue: queue, userID: "a", entryChanged: changed)
    }

    @Test func resolvesOnlyPendingEntriesAndReportsThem() async throws {
        await resolver.open()
        try saveEntry("1", " egg ", in: container)
        try saveEntry("2", "toast", .ok, in: container)
        var changed: [String] = []
        try await makePending { changed.append($0) }.enqueueAll()
        try await eventually { changed == ["1"] }
        #expect(await resolver.texts == ["egg"])
        #expect(try storedEntry("1", in: container).status == .ok && storedEntry("1", in: container).inlineKcal == 70)
        #expect(try storedEntry("1", in: container).updatedAt > date)
        #expect(try storedEntry("1", in: container).mealName == "Name of egg")
    }

    @Test func entryEditedWhileInFlightIsNotOverwritten() async throws {
        try saveEntry("1", "egg", in: container)
        try await makePending().enqueueAll()
        try saveEntry("1", "two eggs", in: container)
        await resolver.open()
        try await eventually { await !queue.contains(entryId: "1") }
        for _ in 0..<100 { await Task.yield() }
        #expect(try storedEntry("1", in: container).status == .pending)
    }

    @Test func stoppingLeavesEntriesPending() async throws {
        try saveEntry("1", "egg", in: container)
        let pending = makePending()
        try await pending.enqueueAll()
        await pending.stop()
        #expect(await !queue.contains(entryId: "1"))
        await resolver.open()
        for _ in 0..<100 { await Task.yield() }
        #expect(try storedEntry("1", in: container).status == .pending)
    }

    @Test(arguments: [(RateLimitReason.minuteLimit, Entry.ErrorReason.minute_limit), (.dayLimit, .rate_limit)])
    func limitsKeepTheirReason(limit: RateLimitReason, reason: Entry.ErrorReason) async throws {
        await resolver.open()
        await resolver.fail(.rateLimit(reason: limit))
        try saveEntry("1", "egg", in: container)
        try await makePending().enqueueAll()
        try await eventually { try storedEntry("1", in: container).errorReason == reason }
    }

    @Test(arguments: [(NutritionAPIError.entitlementRequired(), Entry.ErrorReason.entitlement_required),
                      (.rateLimit(reason: .dayLimit, retryAfterSeconds: 3600), .rate_limit)])
    func blockedEntriesAreRetriedAfterAnUpgrade(refusal: NutritionAPIError, reason: Entry.ErrorReason) async throws {
        await resolver.open()
        await resolver.fail(refusal)
        try saveEntry("1", "egg", in: container)
        try saveEntry("2", "toast", .error, reason: .unknown, in: container)
        let pending = makePending()
        try await pending.enqueueAll()
        try await eventually { try storedEntry("1", in: container).errorReason == reason }
        await resolver.fail(nil)
        try await pending.retryBlocked()
        try await eventually { try storedEntry("1", in: container).status == .ok }
        #expect(try storedEntry("2", in: container).errorReason == .unknown)
    }
}
