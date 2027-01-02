import Foundation
import NoteCalCore
import os
import SwiftData

/// Everything tied to one user's store. `AppSession` replaces it when the user changes.
@MainActor public final class UserServices {
    private static let logger = Logger(subsystem: "NoteCal", category: "session")

    /// Nil when signed out.
    public let userID: String?
    public let container: ModelContainer
    public let sync: SyncService
    public let queue: NutritionQueue
    public let health: HealthSyncService
    public let photos: PhotoSyncService
    public let freeEntries: FreeEntriesStore?
    public var pusher: SyncPusher { sync.pusher }

    let pending: PendingEntries
    private let stores: UserStores
    private let healthClient: HealthClient
    private let isKnownFree: @MainActor () -> Bool
    private var initialSync: Task<Void, Never>?
    private var healthObserver: Task<Void, Never>?
    private var weightImport: Task<Void, Never>?
    private var isStopped = false

    init(userID: String?, backend: AppSession.Backend, dependencies: AppSession.Dependencies,
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         isKnownFree: @escaping @MainActor () -> Bool = { false }, isPro: @escaping @Sendable () async -> Bool) throws {
        self.isKnownFree = isKnownFree
        let stores = dependencies.stores
        let container = try stores.open(userID)
        let pusher = SyncPusher(container: container, remote: backend.sync, defaults: stores.defaults(for: userID), sleep: sleep)
        let health = HealthSyncService(container: container, client: dependencies.health, defaults: stores.defaults(for: userID), sleep: sleep)
        (self.userID, self.container, self.stores, self.health, healthClient) = (userID, container, stores, health, dependencies.health)
        sync = SyncService(container: container, remote: backend.sync, pusher: pusher, defaults: stores.defaults(for: userID))
        let adopted = AdoptedHealthWeights(container: container, defaults: stores.defaults(for: userID))
        sync.adopted = adopted
        let cache = NutritionCache(defaults: stores.defaults(for: userID))
        Task.detached(priority: .utility) { cache.removeExpired() }
        let freeEntries = userID.map { id in
            FreeEntriesStore(defaults: stores.defaults(for: id), isPro: isPro) {
                let status = try await backend.freeEntries()
                // The request uses the session of the moment, which changes before these services do.
                return backend.auth.currentUser?.id.uuidString.lowercased() == id ? status : nil
            }
        }
        self.freeEntries = freeEntries
        queue = NutritionQueue(resolver: backend.nutrition, cache: cache, isPro: isPro, reconcile: backend.reconcile,
                               requestFinished: { await freeEntries?.requestFinished($0) })
        photos = PhotoSyncService(container: container, storage: backend.photos, store: dependencies.photoStore,
                                  defaults: stores.defaults(for: userID), sleep: sleep) { id in
            // `SyncService` pushes these itself once it knows the server has no other version.
            if await !adopted.held.contains(id) { try await pusher.markDirty(table: .weightEntries, id: id) }
        }
        pending = PendingEntries(container: container, queue: queue, userID: userID, freeEntries: freeEntries) { id in
            await Self.logging("Marking an entry") {
                try await pusher.markDirty(table: .foodEntries, id: id)
                try await health.markEntryChanged(id: id)
            }
        }
        freeEntries?.onRefresh = { [weak self, weak pending] in
            await Self.logging("Retrying refused entries") { try await pending?.retryRefused() }
            self?.blockUnexplainedFailures()
        }
    }

    /// The user's `AppSettings`, `HealthSettings` and `SyncState`. `UserDefaults.standard` holds none of them.
    public var defaults: UserDefaults { stores.defaults(for: userID) }

    /// Call when the user connects Apple Health.
    public func startHealthSync() async {
        guard !isStopped else { return }
        if healthObserver == nil {
            // Not `startWeightObserver`, whose imports would never reach Supabase.
            healthObserver = Task { [weak self, changes = healthClient.weightChanges()] in
                for await _ in changes { await self?.importingWeights { health, canImport in if canImport { try await health.pullWeights() } } }
            }
        }
        await importingWeights { health, canImport in
            if canImport { try await health.fullHealthSync() } else { try await health.flush() }
        }
    }

    /// Call when the user disconnects Apple Health.
    public func stopHealthSync() async {
        healthObserver?.cancel()
        healthObserver = nil
        await Self.logging("Clearing the Health queue") { try await health.clearDirty() }
    }

    func setUser() async throws {
        guard let userID else { return }
        try await sync.setUser(userID)
        try await photos.setUser(userID)
    }

    func startInitialSync() {
        guard userID != nil else { return }
        initialSync = Task {
            async let count: Bool? = freeEntries?.refresh()
            await resolvePending()
            await sync.fullSync()
            blockUnexplainedFailures()
            if isHealthEnabled { await startHealthSync() }
            // Storage rejects a photo until its weight row exists, so this follows the first push.
            await photos.flush()
            _ = await count
            guard !Task.isCancelled else { return }
            await Self.logging("Photo prefetch") {
                await photos.ensureCached(paths: try photoReferences())
            }
        }
    }

    func finishInitialSync() async { await initialSync?.value }

    /// RN's foreground and reconnect work, plus a full sync so edits made offline do not wait for the next launch.
    func catchUp() async {
        guard userID != nil else { return }
        await finishInitialSync()
        pending.allowRetries()
        async let count: Bool? = freeEntries?.refresh()
        await resolvePending()
        await sync.fullSync()
        blockUnexplainedFailures()
        await photos.flush()
        if isHealthEnabled { await startHealthSync() }
        _ = await count
    }

    /// Runs after each check it depends on, because they finish in any order.
    func blockUnexplainedFailures() {
        guard let freeEntries, freeEntries.isConfirmed, freeEntries.status?.remaining == 0, isKnownFree() else { return }
        do { try pending.blockUnexplainedFailures() } catch {
            Self.logger.error("Could not block synced entries: \(error.localizedDescription)")
        }
    }

    func retryBlockedEntries() async {
        await Self.logging("Retrying blocked entries") { try await pending.retryBlocked() }
    }

    /// After this, nothing changes the store or talks to the server for this user. Unsynced edits stay marked.
    func stop() async throws {
        isStopped = true
        initialSync?.cancel()
        healthObserver?.cancel()
        // These can still mark records dirty, so they end while the pusher is signed in.
        await pending.stop()
        await health.stop()
        await weightImport?.value
        await photos.stop()
        await pusher.cancelPending()
        // Signing the pusher out clears its sync state, which this user needs again at the next sign-in.
        let state = try SyncState.load(from: defaults)
        try await sync.setUser(nil)
        try await pusher.updateState { @Sendable in $0 = state }
        await initialSync?.value
        await healthObserver?.value
    }

    /// For a deleted account. The remote files matter too: the server only deletes the top level of the user's folder.
    func erasePhotos() async {
        await Self.logging("Erasing photos") { await photos.delete(try photoReferences()) }
    }

    private func photoReferences() throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<WeightEntryRecord>()).flatMap(\.value.photoReferences)
    }

    private var isHealthEnabled: Bool {
        do { return try HealthSettings.load(from: defaults).healthEnabled } catch {
            Self.logger.error("Could not read the Health settings: \(error.localizedDescription)")
            return false
        }
    }

    private func resolvePending() async {
        await Self.logging("Resolving pending entries") { try await pending.resumeAll() }
    }

    /// Weights from Apple Health sync like any other new weight, and `HealthSyncService` does not report them.
    private func importingWeights(_ work: @escaping @MainActor (_ health: HealthSyncService, _ canImport: Bool) async throws -> Void) async {
        let previous = weightImport
        let task = Task {
            await previous?.value
            guard !isStopped else { return }
            await Self.logging("Health sync") {
                // Until the server's weights are here, an import could replace edited ones or duplicate the user's own.
                let canImport = try userID == nil || SyncState.load(from: defaults).lastPull != nil
                let before = try healthWeightIDs()
                let result: Result<Void, any Error>
                do { result = .success(try await work(health, canImport)) } catch { result = .failure(error) }
                for id in try healthWeightIDs().subtracting(before) { try await pusher.markDirty(table: .weightEntries, id: id) }
                try result.get()
            }
        }
        weightImport = task
        await task.value
    }

    private func healthWeightIDs() throws -> Set<String> {
        Set(try ModelContext(container).fetch(FetchDescriptor<WeightEntryRecord>()).filter { $0.source == .health }.map(\.id))
    }

    private static func logging(_ label: String, _ work: () async throws -> Void) async {
        do { try await work() } catch { logger.error("\(label) failed: \(error.localizedDescription)") }
    }
}
