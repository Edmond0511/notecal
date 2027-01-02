import Foundation
import NoteCalCore
import os
import Testing
@testable import NoteCalKit

private typealias Outcome = Result<NutritionResolveResponse, NutritionAPIError>

private actor FakeResolver: NutritionResolving {
    private(set) var started: [String] = []
    private(set) var maxActive = 0
    private var waiting: [String: CheckedContinuation<NutritionResolveResponse, any Error>] = [:]
    private var onSources: [String: @Sendable ([LookupSource]) async -> Void] = [:]

    func resolve(text: String) async throws -> NutritionResolveResponse {
        try await withCheckedThrowingContinuation {
            started.append(text)
            waiting[text] = $0
            maxActive = max(maxActive, waiting.count)
        }
    }

    func resolve(text: String, onSources: @escaping @Sendable ([LookupSource]) async -> Void) async throws -> NutritionResolveResponse {
        self.onSources[text] = onSources
        return try await resolve(text: text)
    }

    func send(_ sources: [LookupSource], for text: String) async { await onSources[text]?(sources) }

    func waitForStarts(_ count: Int) async throws {
        while started.count < count { try await Task.sleep(for: .milliseconds(1)) }
    }

    func finish(_ text: String, _ outcome: Outcome = .success(.fixture())) async throws {
        while waiting[text] == nil { try await Task.sleep(for: .milliseconds(1)) }
        waiting.removeValue(forKey: text)?.resume(with: outcome.mapError { $0 })
    }
}

@Suite(.timeLimit(.minutes(1))) final class NutritionQueueTests {
    private let suite = "NutritionQueueTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let resolver = FakeResolver()
    private let clock = OSAllocatedUnfairLock(initialState: Date(timeIntervalSince1970: 1_768_465_800))
    private let reconciles = OSAllocatedUnfairLock(initialState: 0)
    private let outcomes: AsyncStream<(String, Outcome)>
    private let report: AsyncStream<(String, Outcome)>.Continuation

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
        (outcomes, report) = AsyncStream.makeStream()
    }
    deinit { defaults.removePersistentDomain(forName: suite) }

    private var cache: NutritionCache { NutritionCache(defaults: defaults, now: now) }
    private var now: @Sendable () -> Date { { [clock] in clock.withLock { $0 } } }

    private func makeQueue(isPro: Bool = false, reconciled: Bool = true) -> NutritionQueue {
        NutritionQueue(resolver: resolver, cache: cache, isPro: { isPro }, reconcile: { [reconciles] in
            reconciles.withLock { $0 += 1 }
            return reconciled
        }, now: now)
    }

    private func enqueue(_ ids: String..., on queue: NutritionQueue) async {
        for id in ids {
            await queue.enqueue(entryId: id, text: id, userId: nil) { [report] in report.yield((id, $0)) }
        }
    }

    private func next(_ count: Int) async -> [String: Outcome] {
        var results: [String: Outcome] = [:]
        for await (id, outcome) in outcomes {
            results[id] = outcome
            if results.count == count { break }
        }
        return results
    }

    @Test func runsAtMostThreeInFIFOOrder() async throws {
        let queue = makeQueue()
        await enqueue("a", "b", "c", "d", "e", "f", on: queue)
        try await resolver.waitForStarts(3)
        for (index, id) in ["b", "a", "c"].enumerated() {
            try await resolver.finish(id)
            try await resolver.waitForStarts(4 + index)
        }
        #expect(await Set(resolver.started.prefix(3)) == ["a", "b", "c"])
        #expect(await resolver.started.suffix(3) == ["d", "e", "f"])
        for id in ["d", "e", "f"] { try await resolver.finish(id) }
        #expect(await next(6).count == 6)
        #expect(await resolver.maxActive == 3)
    }

    @Test func assignsItemIdsAndServesRepeatsFromTheCache() async throws {
        let queue = makeQueue()
        await enqueue("egg", on: queue)
        try await resolver.finish("egg")
        let item = try #require(try await next(1)["egg"]?.get().resolved.first)
        #expect(item.id == "egg-item-0-1768465800000" && item.entryId == "egg" && item.source == .fdc)

        await queue.enqueue(entryId: "second", text: "Egg", userId: nil) { [report] in report.yield(("second", $0)) }
        #expect(try await next(1)["second"]?.get().resolved.first?.entryId == "second")
        #expect(await resolver.started == ["egg"])
    }

    @Test func ignoresDuplicatesAndDropsCancelledWork() async throws {
        let queue = makeQueue()
        await enqueue("a", "b", "c", "d", "e", "a", "d", on: queue)
        try await resolver.waitForStarts(3)
        await queue.cancel(entryId: "a")
        await queue.cancel(entryId: "d")
        #expect(await !queue.contains(entryId: "a"))
        #expect(await !queue.contains(entryId: "d"))
        for id in ["a", "b", "c", "e"] { try await resolver.finish(id) }
        #expect(await Set(next(3).keys) == ["b", "c", "e"])
        #expect(await resolver.started.count == 4)
    }

    @Test func publishesSourcesOnlyWhileAnEntryResolves() async throws {
        let (queue, sources) = (makeQueue(), [LookupSource(host: "a.com", icon: Data([1])), LookupSource(host: "b.com")])
        await enqueue("a", "b", "c", on: queue)
        try await resolver.waitForStarts(3)
        for id in ["a", "b", "c"] { await resolver.send(sources, for: id) }
        for id in ["a", "b", "c"] { #expect(await queue.sources[id] == sources) }

        try await resolver.finish("a")
        _ = await next(1)
        #expect(await queue.sources["a"].isEmpty)
        #expect(await queue.sources["b"] == sources)
        try await resolver.finish("b", .failure(.timeout))
        _ = await next(1)
        #expect(await queue.sources["b"].isEmpty)
        #expect(await queue.sources["c"] == sources)
        await queue.cancel(entryId: "c")
        #expect(await queue.sources["c"].isEmpty)
        await resolver.send(sources, for: "c")
        #expect(await queue.sources["c"].isEmpty)

        await queue.enqueue(entryId: "cached", text: "a", userId: nil) { [report] in report.yield(("cached", $0)) }
        _ = await next(1)
        #expect(await resolver.started.count == 3)
        #expect(await queue.sources["cached"].isEmpty)
        try await resolver.finish("c")
    }

    @Test func sourcesStayLongEnoughToBeSeen() async throws {
        let queue = makeQueue()
        await enqueue("a", on: queue)
        try await resolver.waitForStarts(1)
        let start = ContinuousClock.now
        await resolver.send([LookupSource(host: "a.com")], for: "a")
        try await resolver.finish("a")
        _ = await next(1)
        #expect(ContinuousClock.now - start >= NutritionQueue.minimumSourceTime)
    }

    @Test func aCancelledJobKeepsTheSourcesOfItsReplacement() async throws {
        let (queue, sources) = (makeQueue(), [LookupSource(host: "a.com")])
        await enqueue("a", on: queue)
        try await resolver.waitForStarts(1)
        await queue.cancel(entryId: "a")
        await queue.enqueue(entryId: "a", text: "edited", userId: nil) { [report] in report.yield(("a", $0)) }
        try await resolver.waitForStarts(2)
        await resolver.send(sources, for: "edited")
        try await resolver.finish("a")
        // Fills the slots, so the last one starts only once the cancelled job has ended.
        await enqueue("b", "c", on: queue)
        try await resolver.waitForStarts(4)
        #expect(await queue.sources["a"] == sources)

        await queue.clearAll()
        #expect(await queue.sources["a"].isEmpty)
        for id in ["edited", "b", "c"] { try await resolver.finish(id) }
    }

    @Test func rateLimitFailsQueuedAndNewItemsUntilTheCooldownEnds() async throws {
        let queue = makeQueue()
        let limit = NutritionAPIError.rateLimit(reason: .dayLimit, retryAfterSeconds: 200, usedDay: 50, limitDay: 50)
        await enqueue("a", "b", "c", "d", "e", on: queue)
        try await resolver.finish("a", .failure(limit))
        #expect(await next(3) == ["a": .failure(limit), "d": .failure(limit), "e": .failure(limit)])

        await enqueue("f", on: queue)
        #expect(await next(1) == ["f": .failure(.rateLimit(reason: .dayLimit, retryAfterSeconds: 200))])
        clock.withLock { $0 += 80 }
        await enqueue("g", on: queue)
        #expect(await next(1) == ["g": .failure(.rateLimit(reason: .minuteLimit, retryAfterSeconds: 120))])

        clock.withLock { $0 += 120.05 }
        await enqueue("h", on: queue)
        try await resolver.finish("h")
        #expect(try await next(1)["h"]?.get() != nil)
    }

    @Test func entitlementBlockIsStickyUntilCleared() async throws {
        let queue = makeQueue()
        let denied = Outcome.failure(.entitlementRequired())
        await enqueue("a", "b", "c", "d", on: queue)
        try await resolver.finish("a", denied)
        #expect(await next(2) == ["a": denied, "d": denied])
        await enqueue("e", on: queue)
        #expect(await next(1) == ["e": denied])
        #expect(reconciles.withLock { $0 } == 0)

        await queue.clearBlocks()
        await enqueue("f", on: queue)
        try await resolver.finish("f")
        #expect(try await next(1)["f"]?.get() != nil)
        try await resolver.finish("b", denied)
        #expect(await next(1) == ["b": denied])

        await queue.clearAll()
        await enqueue("g", on: queue)
        try await resolver.finish("c")
        try await resolver.finish("g")
        #expect(await Array(next(1).keys) == ["g"])
    }

    @Test(arguments: [NutritionAPIError.entitlementRequired(), .rateLimit(reason: .dayLimit, retryAfterSeconds: 3600)])
    func proUserReconcilesAndRetriesOnce(refusal: NutritionAPIError) async throws {
        let queue = makeQueue(isPro: true)
        await enqueue("a", on: queue)
        try await resolver.finish("a", .failure(refusal))
        try await resolver.finish("a")
        #expect(try await next(1)["a"]?.get() != nil)
        #expect(reconciles.withLock { $0 } == 1)
    }

    @Test func secondDenialBlocksProUser() async throws {
        let queue = makeQueue(isPro: true)
        let denied = Outcome.failure(.entitlementRequired())
        await enqueue("a", on: queue)
        try await resolver.finish("a", denied)
        try await resolver.finish("a", denied)
        #expect(await next(1) == ["a": denied])
        await enqueue("b", on: queue)
        #expect(await next(1) == ["b": denied])
        #expect(await resolver.started == ["a", "a"])
    }

    @Test(arguments: [true, false]) func otherRecoveryFailuresFailOnlyThatEntry(reconciled: Bool) async throws {
        let queue = makeQueue(isPro: true, reconciled: reconciled)
        await enqueue("a", "b", "c", "d", on: queue)
        try await resolver.finish("a", .failure(.entitlementRequired()))
        if reconciled { try await resolver.finish("a", .failure(.timeout)) }
        #expect(await next(1) == ["a": .failure(reconciled ? .timeout : .serviceUnavailable)])
        try await resolver.finish("d")
        #expect(try await next(1)["d"]?.get() != nil)
        for id in ["b", "c"] { try await resolver.finish(id) }
        #expect(await next(2).count == 2)
    }

    @Test func failedRetryClearsABlockSetMeanwhile() async throws {
        let queue = makeQueue(isPro: true)
        let denied = Outcome.failure(.entitlementRequired())
        await enqueue("a", "b", on: queue)
        try await resolver.finish("a", denied)
        try await resolver.finish("a", denied)
        #expect(await next(1) == ["a": denied])
        try await resolver.finish("b", denied)
        try await resolver.finish("b", .failure(.timeout))
        #expect(await next(1) == ["b": .failure(.timeout)])
        await enqueue("c", on: queue)
        try await resolver.finish("c")
        #expect(try await next(1)["c"]?.get() != nil)
    }
}
