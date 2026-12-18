import Foundation
import NoteCalCore

public protocol NutritionResolving: Sendable {
    func resolve(text: String) async throws -> NutritionResolveResponse
}

extension NutritionAPI: NutritionResolving {}

public actor NutritionQueue {
    public typealias Completion = @Sendable (Result<NutritionResolveResponse, NutritionAPIError>) -> Void

    public static let maxConcurrent = 3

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

    private var queued: [Job] = []
    private var active: [UUID: (entryId: String, task: Task<Void, Never>)] = [:]
    private var pausedUntil = Date.distantPast
    private var entitlementBlock: NutritionAPIError?

    public init(resolver: any NutritionResolving, cache: NutritionCache, isPro: @escaping @Sendable () async -> Bool,
                reconcile: @escaping @Sendable () async -> Bool, now: @escaping @Sendable () -> Date = { Date() }) {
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
    public func cancel(entryId: String) {
        queued.removeAll { $0.entryId == entryId }
        for job in active.values where job.entryId == entryId { job.task.cancel() }
    }

    public func clearEntitlementBlock() { entitlementBlock = nil }

    /// For sign-out and account switches: the next user must not inherit work, cooldown or block.
    public func clearAll() {
        queued = []
        for job in active.values { job.task.cancel() }
        pausedUntil = .distantPast
        entitlementBlock = nil
    }

    private func drain() {
        while active.count < Self.maxConcurrent, !queued.isEmpty {
            let job = queued.removeFirst()
            active[job.id] = (job.entryId, Task { await run(job) })
        }
    }

    private func run(_ job: Job) async {
        let result = await result(for: job)
        active[job.id] = nil
        if !Task.isCancelled {
            job.completion(result)
            if case .failure(let error) = result { stopQueueIfNeeded(for: error) }
        }
        drain()
    }

    private func result(for job: Job) async -> Result<NutritionResolveResponse, NutritionAPIError> {
        let first = await attempt(job)
        guard case .failure(.entitlementRequired) = first, await isPro() else { return first }

        // The server may not know about a fresh purchase yet. Only a second denial may block the queue:
        // a user who is already Pro never triggers the purchase event that clears it.
        let retry = await reconcile() && !Task.isCancelled ? await attempt(job) : .failure(.serviceUnavailable)
        if case .failure(.entitlementRequired) = retry { return retry }
        if !Task.isCancelled { entitlementBlock = nil }
        return retry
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
            response = try await resolver.resolve(text: job.text)
            try cache.store(response, userId: job.userId, foodText: job.text)
        }
        response.resolved = EntryParsing.assignItemIds(response.resolved, entryId: job.entryId, now: now())
        return response
    }

    private func stopQueueIfNeeded(for error: NutritionAPIError) {
        switch error {
        case .rateLimit(_, let retryAfterSeconds, _, _, _, _):
            pausedUntil = max(pausedUntil, now().addingTimeInterval(retryAfterSeconds))
        case .entitlementRequired:
            entitlementBlock = error
        default:
            return
        }
        let failed = queued
        queued = []
        for job in failed { job.completion(.failure(error)) }
    }
}
