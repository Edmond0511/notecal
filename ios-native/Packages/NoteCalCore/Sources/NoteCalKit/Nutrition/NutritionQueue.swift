import Foundation
import NoteCalCore
import Observation

public protocol NutritionResolving: Sendable {
    func resolve(text: String) async throws -> NutritionResolveResponse
    func resolve(text: String, onSources: @escaping @Sendable ([LookupSource]) async -> Void) async throws -> NutritionResolveResponse
}

extension NutritionResolving {
    public func resolve(text: String, onSources: @escaping @Sendable ([LookupSource]) async -> Void) async throws -> NutritionResolveResponse {
        try await resolve(text: text)
    }
}

extension NutritionAPI: NutritionResolving {}

/// The sites read so far for entries that are still being resolved.
@MainActor @Observable public final class PendingSources {
    private var jobs: [String: (id: UUID, sources: [LookupSource], shownAt: ContinuousClock.Instant)] = [:]

    nonisolated init() {}

    public subscript(entryId: String) -> [LookupSource] { jobs[entryId]?.sources ?? [] }

    fileprivate func set(_ sources: [LookupSource], entryId: String, job: UUID) {
        // A timed-out request can still get here after its job was cleared.
        guard !Task.isCancelled else { return }
        jobs[entryId] = (job, sources, .now)
    }

    fileprivate func shownAt(entryId: String, job: UUID) -> ContinuousClock.Instant? {
        jobs[entryId].flatMap { $0.id == job ? $0.shownAt : nil }
    }

    /// With a `job`, keeps sources that belong to a newer one.
    fileprivate func clear(entryId: String, job: UUID? = nil) {
        guard let current = jobs[entryId], job == nil || current.id == job else { return }
        jobs[entryId] = nil
    }

    fileprivate func clearAll() { jobs = [:] }
}

public actor NutritionQueue {
    public typealias Completion = @Sendable (Result<NutritionResolveResponse, NutritionAPIError>) -> Void

    public static let maxConcurrent = 3
    static let minimumSourceTime = Duration.seconds(0.9)

    public nonisolated let sources = PendingSources()

    private struct Job {
        let id = UUID()
        let entryId: String
        let text: String
        let userId: String?
        let completion: Completion
    }

    private let resolver: any NutritionResolving
    private let cache: NutritionCache
    private let isPro: @Sendable () async -> Bool
    private let reconcile: @Sendable () async -> Bool
    private let now: @Sendable () -> Date
    private let requestFinished: @Sendable (Result<FreeEntries?, any Error>) async -> Void

    private var queued: [Job] = []
    private var active: [UUID: (entryId: String, task: Task<Void, Never>)] = [:]
    private var pausedUntil = Date.distantPast
    private var entitlementBlock: NutritionAPIError?

    public init(resolver: any NutritionResolving, cache: NutritionCache, isPro: @escaping @Sendable () async -> Bool,
                reconcile: @escaping @Sendable () async -> Bool, now: @escaping @Sendable () -> Date = { Date() },
                requestFinished: @escaping @Sendable (Result<FreeEntries?, any Error>) async -> Void = { _ in }) {
        self.requestFinished = requestFinished
        (self.resolver, self.cache, self.isPro, self.reconcile, self.now) = (resolver, cache, isPro, reconcile, now)
    }

    /// Ignored while `entryId` is already queued or in flight; after an edit, call `cancel` first.
    public func enqueue(entryId: String, text: String, userId: String?, completion: @escaping Completion) {
        guard !contains(entryId: entryId) else { return }
        let cooldown = pausedUntil.timeIntervalSince(now()).rounded(.up)
        if cooldown > 0 {
            completion(.failure(.rateLimit(reason: cooldown > 120 ? .dayLimit : .minuteLimit, retryAfterSeconds: cooldown)))
        } else if let entitlementBlock {
            completion(.failure(entitlementBlock))
        } else {
            queued.append(Job(entryId: entryId, text: text, userId: userId, completion: completion))
            drain()
        }
    }

    public func contains(entryId: String) -> Bool {
        queued.contains { $0.entryId == entryId } || active.values.contains { $0.entryId == entryId && !$0.task.isCancelled }
    }

    /// Drops the entry's work, queued or in flight, without calling its completion.
    public func cancel(entryId: String) async {
        queued.removeAll { $0.entryId == entryId }
        for job in active.values where job.entryId == entryId { job.task.cancel() }
        await sources.clear(entryId: entryId)
    }

    /// For when the user becomes Pro.
    public func clearBlocks() { (entitlementBlock, pausedUntil) = (nil, .distantPast) }

    /// For sign-out and account switches: the next user must not inherit work, cooldown or block.
    public func clearAll() async {
        queued = []
        for job in active.values { job.task.cancel() }
        pausedUntil = .distantPast
        entitlementBlock = nil
        await sources.clearAll()
    }

    private func drain() {
        while active.count < Self.maxConcurrent, !queued.isEmpty {
            let job = queued.removeFirst()
            active[job.id] = (job.entryId, Task { await run(job) })
        }
    }

    private func run(_ job: Job) async {
        let result = await result(for: job)
        await sources.clear(entryId: job.entryId, job: job.id)
        active[job.id] = nil
        if !Task.isCancelled {
            job.completion(result)
            if case .failure(let error) = result { stopQueueIfNeeded(for: error) }
        }
        drain()
    }

    private func result(for job: Job) async -> Result<NutritionResolveResponse, NutritionAPIError> {
        let first = await attempt(job)
        guard case .failure(let error) = first, Self.isRefusedWithoutPro(error), await isPro() else { return first }

        // The server may not know about a fresh purchase yet. Only a second denial may block the queue:
        // a user who is already Pro never triggers the purchase event that clears it.
        let retry = await reconcile() && !Task.isCancelled ? await attempt(job) : .failure(.serviceUnavailable)
        if case .failure(.entitlementRequired) = retry { return retry }
        if !Task.isCancelled { entitlementBlock = nil }
        return retry
    }

    private static func isRefusedWithoutPro(_ error: NutritionAPIError) -> Bool {
        switch error {
        // The empty pool of free entries. A user's own day limit says how much they used.
        case .entitlementRequired, .rateLimit(.dayLimit, _, nil, _, _, _): true
        default: false
        }
    }

    private func attempt(_ job: Job) async -> Result<NutritionResolveResponse, NutritionAPIError> {
        do {
            return .success(try await resolve(job))
        } catch {
            return .failure(error as? NutritionAPIError ?? .other(message: error.localizedDescription, status: nil))
        }
    }

    private func resolve(_ job: Job) async throws -> NutritionResolveResponse {
        var response: NutritionResolveResponse
        if let cached = cache.response(userId: job.userId, foodText: job.text) {
            response = cached
        } else {
            response = try await request(job)
            try cache.store(response, userId: job.userId, foodText: job.text)
            // A restaurant's page can arrive together with the result, and its icon would never be seen.
            if let shownAt = await sources.shownAt(entryId: job.entryId, job: job.id) {
                try await Task.sleep(until: shownAt + Self.minimumSourceTime, clock: .continuous)
            }
        }
        response.resolved = EntryParsing.assignItemIds(response.resolved, entryId: job.entryId, now: now())
        return response
    }

    private func request(_ job: Job) async throws -> NutritionResolveResponse {
        do {
            let response = try await resolver.resolve(text: job.text) { await self.publish($0, for: job) }
            if !Task.isCancelled { await requestFinished(.success(response.freeEntries)) }
            return response
        } catch {
            if !Task.isCancelled { await requestFinished(.failure(error)) }
            throw error
        }
    }

    private func publish(_ found: [LookupSource], for job: Job) async {
        guard active[job.id]?.task.isCancelled == false else { return }
        await sources.set(found, entryId: job.entryId, job: job.id)
    }

    private func stopQueueIfNeeded(for error: NutritionAPIError) {
        switch error {
        case .rateLimit(_, let retryAfterSeconds, _, _, _, _):
            pausedUntil = max(pausedUntil, now().addingTimeInterval(retryAfterSeconds))
        case .entitlementRequired(let reason, _):
            // `AppSession.canUseAI` stops these, and a block here could outlast a purchase or a raised limit.
            if reason != NutritionAPIError.freeEntriesUsed { entitlementBlock = error }
        default:
            return
        }
        let failed = queued
        queued = []
        for job in failed { job.completion(.failure(error)) }
    }
}
