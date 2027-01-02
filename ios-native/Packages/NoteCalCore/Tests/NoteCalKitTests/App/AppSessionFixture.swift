import Foundation
import NoteCalCore
import Supabase
import SwiftData
import Testing
import UserNotifications
@testable import NoteCalKit

@MainActor final class EventLog { var events: [String] = [] }

@MainActor final class FakeSessionAuth: SessionAuth {
    struct Offline: Error {}
    var currentUser: User?
    var signOutFails = false
    let (changes, continuation) = AsyncStream<Void>.makeStream()

    func change(to user: User?) {
        currentUser = user
        continuation.yield()
    }

    func signOut() async throws {
        change(to: nil)
        if signOutFails { throw Offline() }
    }
}

@MainActor private final class FakeSessionPurchases: PurchasesClient {
    let log: EventLog
    var proUserID: String?
    var beforeLogIn: @MainActor () async throws -> Void = {}
    private var userID: String?
    private var customer: ProCustomer { ProCustomer(pro: userID != nil && userID == proUserID ? ProEntitlement() : nil) }
    let (customerUpdates, updates) = AsyncStream<ProCustomer>.makeStream()

    init(log: EventLog) { self.log = log }

    func configure(apiKey: String) { log.events.append("configure purchases") }
    func logIn(userID: String) async throws -> ProCustomer {
        log.events.append("logIn \(userID)")
        try await beforeLogIn()
        self.userID = userID
        return customer
    }
    func logOut() async throws {
        log.events.append("logOut")
        userID = nil
    }
    func customerInfo(forceFetch: Bool) async throws -> ProCustomer {
        log.events.append("customerInfo")
        return customer
    }
    func restorePurchases() async throws -> ProCustomer { customer }
    func purchase(_ package: ProPackage) async throws -> ProCustomer? { nil }
    func currentOffering() async throws -> [ProPackage]? { nil }
    func isEligibleForTrial(productID: String) async -> Bool { false }
}

actor FakeSessionPhotos: PhotoStorage {
    private(set) var uploads: [String] = []
    private(set) var downloads: [String] = []
    private(set) var removed: [String] = []

    private var failure: (any Error)?

    func fail(with error: (any Error)?) { failure = error }
    func upload(_ jpeg: Data, to path: String) throws {
        uploads.append(path)
        if let failure { throw failure }
    }
    func download(_ path: String) -> Data {
        downloads.append(path)
        return Data()
    }
    func remove(_ paths: [String]) { removed += paths }
}

@MainActor final class FakeReminderCenter: NotificationCenterClient {
    var pending: [String] = []
    func requestAuthorization() async throws -> Bool { true }
    func add(_ request: UNNotificationRequest) async throws { pending.append(request.identifier) }
    func removePending(identifiers: [String]) { pending.removeAll(where: identifiers.contains) }
    func removeAllPending() { pending = [] }
}

final class FakeNetwork: NetworkMonitoring {
    let (isOnline, continuation) = AsyncStream<Bool>.makeStream()
}

/// Stops a test's sessions before its temporary stores are deleted. Otherwise a debounced push, up to two seconds later, reads a deleted store.
struct StopsSessions: SuiteTrait, TestTrait, TestScoping {
    @MainActor final class Sessions {
        @TaskLocal static var current: Sessions?
        var launched: [AppSession] = []

        func stop() async throws {
            for services in launched.compactMap(\.services) {
                await services.stopHealthSync()
                try await services.stop()
            }
            // The sessions' own tasks inherit `current`, so keeping them here would leak them and their stores.
            launched = []
        }
    }

    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        let sessions = await Sessions()
        let result: Result<Void, any Error>
        do { result = .success(try await Sessions.$current.withValue(sessions) { try await function() }) } catch { result = .failure(error) }
        try await sessions.stop()
        try result.get()
    }
}

extension Trait where Self == StopsSessions {
    static var stopsSessions: Self { Self() }
}

@MainActor final class AppSessionFixture {
    struct DeletionFailed: Error {}
    let temporary = TemporaryStores()
    let log = EventLog()
    let auth = FakeSessionAuth()
    let remote = FakeRemote()
    let photos = FakeSessionPhotos()
    let health = FakeHealthSyncStore()
    let resolver = GatedResolver(isOpen: false)
    let reminders = FakeReminderCenter()
    let network = FakeNetwork()
    let clock = HealthSyncClock()
    var deletionFails = false
    let device: UserDefaults
    var importRN: @MainActor (ModelContainer, UserDefaults) throws -> Void = { _, _ in }
    var proUserID: String?
    var server: FakeFreeEntriesServer?
    var beforeLogIn: @MainActor () async throws -> Void = {}
    var beforeCount: @MainActor () async -> Void = {}
    private let deviceSuite = "AppSessionDevice-\(UUID().uuidString)"

    var stores: UserStores { temporary.stores }
    var photoStore: PhotoStore { PhotoStore(directory: temporary.directory.appending(path: "photos"), cacheDirectory: temporary.directory.appending(path: "cache")) }

    init() async {
        device = UserDefaults(suiteName: deviceSuite)!
        await remote.setSession(.failure(URLError(.notConnectedToInternet)))
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: deviceSuite) }

    static func user(_ id: String) -> User {
        User(id: UUID(uuidString: id)!, appMetadata: [:], userMetadata: [:], aud: "", createdAt: .now, updatedAt: .now)
    }

    private(set) var deletedAppleCode: String?

    func makeSession() -> AppSession {
        let session = AppSession(dependencies: makeDependencies())
        // Crashes when the suite lacks `.stopsSessions`.
        StopsSessions.Sessions.current!.launched.append(session)
        return session
    }

    func makeDependencies() -> AppSession.Dependencies {
        let purchases = FakeSessionPurchases(log: log)
        (purchases.proUserID, purchases.beforeLogIn) = (proUserID, beforeLogIn)
        return .init(
            importRN: { [log, importRN] in
                log.events.append("import")
                try importRN($0, $1)
            },
            makeBackend: { [self] in
                log.events.append("backend")
                return .init(auth: auth, sync: remote, photos: photos, nutrition: server ?? resolver, reconcile: { true },
                             deleteAccount: { [self] in try await deleteAccount(appleCode: $0) },
                             freeEntries: { [server, auth, beforeCount] in
                                 await beforeCount()
                                 return try await server?.status(of: auth.currentUser)
                             })
            },
            stores: stores, deviceDefaults: device, revenueCatKey: "key", purchases: purchases,
            health: HealthClient(store: health), photoStore: photoStore, reminders: ReminderScheduler(center: reminders),
            forgetGoogleAccount: { [log] in log.events.append("forget google") },
            network: network, sleep: { [clock] in await clock.sleep($0) }
        )
    }

    private func deleteAccount(appleCode: String?) throws {
        if deletionFails { throw DeletionFailed() }
        log.events.append("delete account")
        deletedAppleCode = appleCode
    }

    func launch(as id: String? = nil) async throws -> AppSession {
        auth.currentUser = id.map(Self.user)
        let session = makeSession()
        try await session.launch()
        return session
    }

    func state(_ id: String) throws -> SyncState { try SyncState.load(from: stores.defaults(for: id)) }

    func enableHealth(for id: String) throws {
        var settings = try HealthSettings.load(from: stores.defaults(for: id))
        settings.healthEnabled = true
        try settings.save(to: stores.defaults(for: id))
    }

    /// Denied writes keep the Health marks queued, however long the test takes.
    func queueHealthMarks(for id: String) async throws {
        await health.fail { _, _ in .notAuthorized }
        health.setSharingDenied(true)
        try enableHealth(for: id)
    }

    func saveWeight(_ id: String, photos: [String], in container: ModelContainer) throws {
        let context = ModelContext(container)
        context.insert(WeightEntryRecord(WeightEntry(id: id, date: "20260115", weightKg: 80, photoUris: photos, createdAt: .now)))
        try context.save()
    }
}
