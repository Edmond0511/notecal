import Foundation
import NoteCalCore
import Observation
import os
import Supabase
import SwiftData

/// Owns the current user's services and replaces them when the user changes.
@MainActor @Observable public final class AppSession {
    static let reconnectDelay = Duration.seconds(2)
    static let importedKey = "rn-import-finished"
    private static let freeCallsPrefix = "free-ai-calls:"
    private static let logger = Logger(subsystem: "NoteCal", category: "session")

    public private(set) var user: User?
    /// Nil before launch and while the user changes: show the splash screen.
    public private(set) var services: UserServices?
    public private(set) var backend: Backend?
    public private(set) var subscriptions: SubscriptionService?
    /// The RN data could not be read, and the app started without it.
    public private(set) var importError: MMKVImportError?
    /// The user's store could not be opened. Call `launch` to try again.
    public private(set) var openError: (any Error)?

    public private(set) var isOnline = true

    public var container: ModelContainer? { services?.container }
    public var firstSyncDone: Bool { services?.sync.firstSyncDone ?? false }
    public var reminders: ReminderScheduler { dependencies.reminders }
    /// Counts per device and user, so signing out does not restore free calls.
    public var freeCalls: FreeCallCounter { FreeCallCounter(defaults: dependencies.deviceDefaults) }

    @ObservationIgnored private let dependencies: Dependencies
    @ObservationIgnored private var authChanges: Task<Void, Never>?
    @ObservationIgnored private var lastSwitch: Task<Void, any Error>?
    @ObservationIgnored private var networkChanges: Task<Void, Never>?
    @ObservationIgnored private var reconnect: Task<Void, Never>?
    /// Kept until the switch, because the server may end the session before `deleteAccount` does.
    @ObservationIgnored private var deletedUserID: String?

    public convenience init(config: NoteCalConfig) { self.init(dependencies: .live(config)) }

    public init(dependencies: Dependencies) { self.dependencies = dependencies }

    /// Returns after the first sync; `services` is set much earlier. If it throws, no user data is open and it can be called again.
    public func launch() async throws {
        guard services == nil else { return }
        if backend == nil {
            try importRN()
            let backend = dependencies.makeBackend()
            self.backend = backend
            let subscriptions = SubscriptionService(client: dependencies.purchases) { [reconcile = backend.reconcile] in _ = await reconcile() }
            subscriptions.onProBecameTrue = { [weak self] in
                Task { await self?.services?.retryBlockedEntries() }
            }
            subscriptions.configure(apiKey: dependencies.revenueCatKey)
            self.subscriptions = subscriptions
        }
        guard let auth = backend?.auth else { return }
        try await switchUser(to: auth.currentUser)
        purgeUnusedStores()
        followAuthChanges(auth)
        followNetworkChanges()
        await services?.finishInitialSync()
    }

    /// Happens by itself after a sign-in through `AuthService`. Returns after the first sync.
    public func didSignIn(_ user: User) async throws {
        try await switchUser(to: user)
        await services?.finishInitialSync()
    }

    /// Keeps the user's data on the device for their next sign-in.
    public func signOut() async throws {
        await endAuthSession()
        try await switchUser(to: nil)
    }

    /// If this throws, the account still exists and the user stays signed in, unless only the local cleanup failed.
    public func deleteAccount(appleCode: String? = nil) async throws {
        guard let backend, let subscriptions, let services, let id = services.userID else { return }
        try await backend.deleteAccount(appleCode)
        deletedUserID = id
        // RevenueCat recreates the customer at the next launch unless it is logged out too.
        await subscriptions.syncAuth(userID: nil)
        await services.erasePhotos()
        await endAuthSession()
        try await switchUser(to: nil)
    }

    /// Call when the scene becomes active.
    public func foregrounded() async {
        if let id = services?.userID { dependencies.stores.markUsed(id) }
        async let refresh: Void? = subscriptions?.refreshOnForeground()
        if isOnline { await services?.catchUp() }
        _ = await refresh
    }

    /// Runs by itself two seconds after the connection returns.
    public func reconnected() async { await services?.catchUp() }

    private func endAuthSession() async {
        do { try await backend?.auth.signOut() } catch {
            Self.logger.warning("The server did not confirm the sign-out: \(error.localizedDescription)")
        }
    }

    /// Covers sessions that the server revokes as well as every sign-in.
    private func followAuthChanges(_ auth: any SessionAuth) {
        guard authChanges == nil else { return }
        authChanges = Task { [weak self, changes = auth.changes] in
            for await _ in changes {
                // `switchUser` keeps the failure in `openError`.
                try? await self?.switchUser(to: auth.currentUser)
            }
        }
    }

    private func followNetworkChanges() {
        guard networkChanges == nil else { return }
        networkChanges = Task { [weak self, updates = dependencies.network.isOnline] in
            var isFirst = true
            for await isOnline in updates {
                // The launch itself covers the first state.
                self?.networkChanged(isOnline: isOnline, reconnects: !isFirst)
                isFirst = false
            }
        }
    }

    private func networkChanged(isOnline: Bool, reconnects: Bool) {
        self.isOnline = isOnline
        reconnect?.cancel()
        guard isOnline, reconnects else { return }
        reconnect = Task { [weak self, sleep = dependencies.sleep] in
            do {
                try await sleep(Self.reconnectDelay)
                try Task.checkCancellation()
            } catch { return }
            await self?.reconnected()
        }
    }

    /// Switches run one at a time, in order.
    private func switchUser(to user: User?) async throws {
        let previous = lastSwitch
        let task = Task {
            _ = await previous?.result
            do {
                try await replaceServices(for: user)
                openError = nil
            } catch {
                Self.logger.error("Could not switch user: \(error.localizedDescription)")
                openError = error
                throw error
            }
        }
        lastSwitch = task
        try await task.value
    }

    private func replaceServices(for user: User?) async throws {
        guard let backend, let subscriptions else { return }
        // Postgres and RN use lowercase ids. RevenueCat would treat another case as a new customer.
        let id = user?.id.uuidString.lowercased()
        if let services, services.userID == id {
            self.user = user
            return
        }
        let old = services
        (services, self.user) = (nil, nil)
        Task { await subscriptions.syncAuth(userID: id) }
        if let old {
            try await old.stop()
            if let oldID = old.userID {
                if oldID == deletedUserID {
                    try erase(oldID)
                } else {
                    try dependencies.stores.carryPreferences(from: oldID)
                }
            }
        }
        if old?.userID != nil, id == nil { dependencies.forgetGoogleAccount() }

        let new = try UserServices(userID: id, backend: backend, dependencies: dependencies) { await subscriptions.isPro }
        try await new.setUser()
        (services, self.user) = (new, user)
        applyReminders(try AppSettings.load(from: new.defaults))
        new.startInitialSync()
    }

    private func purgeUnusedStores() {
        do { try dependencies.stores.purgeUnused(except: services?.userID) } catch {
            Self.logger.error("Could not purge unused stores: \(error.localizedDescription)")
        }
    }

    private func erase(_ userID: String) throws {
        dependencies.deviceDefaults.removeObject(forKey: Self.freeCallsPrefix + userID)
        try dependencies.stores.delete(userID)
        deletedUserID = nil
    }

    private func applyReminders(_ settings: AppSettings) {
        Task {
            do { try await reminders.apply(reminders: settings.mealReminders, enabled: settings.notificationsEnabled) } catch {
                Self.logger.error("Could not schedule reminders: \(error.localizedDescription)")
            }
        }
    }

    /// The RN user is only known after the import, so it goes through the anonymous store.
    private func importRN() throws {
        let device = dependencies.deviceDefaults, stores = dependencies.stores
        guard !device.bool(forKey: Self.importedKey) else { return }
        let container = try stores.open(nil), defaults = stores.defaults(for: nil)
        do {
            try dependencies.importRN(container, defaults)
        } catch let error as MMKVImportError {
            Self.logger.error("RN import failed: \(String(describing: error))")
            return importError = error
        }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.freeCallsPrefix) {
            device.set(max(device.integer(forKey: key), defaults.integer(forKey: key)), forKey: key)
        }
        if let id = try SyncState.load(from: defaults).lastSignedInUserID { _ = try stores.open(id.lowercased()) }
        // Set last, so a crash repeats the steps above.
        device.set(true, forKey: Self.importedKey)
    }
}
