import Foundation
import Observation
import os
import SwiftData

@MainActor @Observable public final class SyncService {
    private static let logger = Logger(subsystem: "NoteCal", category: "sync")

    /// Route gating waits for this. True once a sync has ended, even in failure, so being offline never blocks the app.
    public private(set) var firstSyncDone = false

    @ObservationIgnored public let pusher: SyncPusher
    @ObservationIgnored private let puller: SyncPuller
    @ObservationIgnored private let remote: any SyncRemote
    @ObservationIgnored var adopted: AdoptedHealthWeights?
    @ObservationIgnored private var userID: String?
    @ObservationIgnored private var running: Task<Void, Never>?

    /// `pusher` must use the same container and defaults.
    public init(container: ModelContainer, remote: any SyncRemote, pusher: SyncPusher, defaults: sending UserDefaults = .standard) {
        (self.remote, self.pusher) = (remote, pusher)
        puller = SyncPuller(container: container, remote: remote, pusher: pusher, defaults: defaults)
    }

    /// Call this instead of `pusher.setUser`. Waits for a running sync to stop, so it cannot write the old user's data later.
    public func setUser(_ id: String?) async throws {
        if id != userID {
            (userID, firstSyncDone) = (id, false)
            running?.cancel()
            await running?.value
        }
        try await pusher.setUser(id)
    }

    /// Pushes local changes, then pulls. Returns at once if a sync is already running.
    public func fullSync() async {
        guard let userID, running == nil else { return }
        let task = Task {
            await sync(userID: userID)
            running = nil
            if !Task.isCancelled { firstSyncDone = true }
        }
        running = task
        await task.value
    }

    private func sync(userID: String) async {
        guard await sessionMatches(userID) else { return }
        do {
            if try await !puller.hasPulled() { try await markFirstPush() }
            try await pusher.flushDirty()
            try await puller.pull(userID: userID)
            if try await puller.hasPulled() { try await pushAdoptedWeights(userID: userID) }
        } catch {
            Self.logger.error("Full sync failed: \(error.localizedDescription)")
        }
    }

    /// Leaves out the adopted Health weights, except any the user edited after signing in.
    private func markFirstPush() async throws {
        var held: Set<String> = []
        if let adopted { held = adopted.held.subtracting(try SyncState.load(from: adopted.defaults).dirty[.weightEntries]) }
        try await pusher.markAllLocalDirty()
        try await pusher.updateState { @Sendable [held] in $0.dirty[.weightEntries].removeAll(where: held.contains) }
    }

    /// Asks the server for every weight, because a pulled row looks the same locally as one the server lacks.
    private func pushAdoptedWeights(userID: String) async throws {
        guard let adopted, !adopted.held.isEmpty else { return }
        let rows = try await remote.fetchChanged(WeightEntryRow.self, table: .weightEntries, since: nil, userID: userID)
        try Task.checkCancellation()
        let new = try adopted.reconcile(serverIDs: Set(rows.map(\.id)))
        try await pusher.updateState { @Sendable in $0.dirty.insert(new, in: .weightEntries) }
        // A sign-out in between restores the older dirty list, so the weights must stay held.
        try Task.checkCancellation()
        adopted.release()
        try await pusher.flushDirty()
    }

    /// Only a definite mismatch stops the sync. RLS still guards writes when the check itself fails.
    private func sessionMatches(_ userID: String) async -> Bool {
        do {
            // UUID strings are uppercase in Swift and lowercase in Postgres.
            let matches = try await remote.sessionUserID().lowercased() == userID.lowercased()
            if !matches { Self.logger.warning("Session user does not match the sync user, sync aborted") }
            return matches
        } catch {
            Self.logger.warning("Could not verify the session, syncing anyway: \(error.localizedDescription)")
            return true
        }
    }
}
