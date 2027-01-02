import Foundation
import NoteCalCore
import Observation
import os

/// One user's free AI entries, as last reported by the server.
@MainActor @Observable public final class FreeEntriesStore {
    private static let key = "free-entries"
    private static let logger = Logger(subsystem: "NoteCal", category: "free entries")

    /// Nil until the server has answered once on this device.
    public private(set) var status: FreeEntries?
    /// False while `status` may be out of date: before the first answer since launch, and after a failed refresh.
    @ObservationIgnored private(set) var isConfirmed = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isPro: @Sendable () async -> Bool
    @ObservationIgnored private let fetch: () async throws -> FreeEntries?
    @ObservationIgnored private var revision = 0
    /// Lines blocked before this user ever ran out must not use up the free entries.
    @ObservationIgnored private(set) var hasRunOut = false
    @ObservationIgnored var onRefresh: (() async -> Void)?

    init(defaults: UserDefaults, isPro: @escaping @Sendable () async -> Bool = { false }, fetch: @escaping () async throws -> FreeEntries?) {
        (self.defaults, self.isPro, self.fetch) = (defaults, isPro, fetch)
        status = defaults.data(forKey: Self.key).flatMap { try? NoteCalJSON.decoder.decode(FreeEntries.self, from: $0) }
        hasRunOut = status?.remaining == 0
    }

    /// The only way the count goes down. Returns whether the server answered.
    @discardableResult public func refresh() async -> Bool {
        do {
            var latest: FreeEntries?, before: Int
            repeat {
                before = revision
                latest = try await fetch()
                // A count that arrived during the request may be newer than this one.
            } while revision != before
            isConfirmed = latest != nil
            guard let latest else { return false }
            save(latest)
            await onRefresh?()
            return true
        } catch {
            isConfirmed = false
            Self.logger.error("Could not read the free entries: \(error.localizedDescription)")
            return false
        }
    }

    /// For counts from AI answers, which can arrive out of order.
    public func update(_ answer: FreeEntries) {
        if let status, status.limit == answer.limit, status.used > answer.used { save(status) } else { save(answer) }
    }

    /// Call after every AI request, but not for an answer from the phone's own cache.
    public func requestFinished(_ result: Result<FreeEntries?, any Error>) {
        let count: FreeEntries? = switch result {
        case .success(let count): count
        case .failure(NutritionAPIError.entitlementRequired(NutritionAPIError.freeEntriesUsed, let count)):
            count ?? status.map { FreeEntries(used: max($0.used, $0.limit), limit: $0.limit) }
        case .failure: nil
        }
        if let count { update(count) }
        // The server takes an entry back when a request fails, so a used-up count is checked too.
        guard count == nil || status?.remaining == 0 else { return }
        Task { await refreshUnlessPro() }
    }

    func refreshUnlessPro() async { if await !isPro() { await refresh() } }

    /// How many refused lines may be looked up again. Pro users have their own retry.
    func entriesToRetry() async -> Int {
        guard await !isPro(), hasRunOut, let status else { return 0 }
        return status.remaining
    }

    private func save(_ status: FreeEntries) {
        revision += 1
        self.status = status
        if status.remaining == 0 { hasRunOut = true }
        defaults.set(try? NoteCalJSON.encoder.encode(status), forKey: Self.key)
    }
}
