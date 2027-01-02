import Foundation
import GoogleSignIn
import NoteCalCore
import Supabase
import SwiftData

@MainActor public protocol SessionAuth {
    /// The user of the stored session, available without a request.
    var currentUser: User? { get }
    /// Yields after every change of `currentUser`.
    var changes: AsyncStream<Void> { get }
    /// `currentUser` is nil afterwards, even when this throws.
    func signOut() async throws
}

extension AppSession {
    /// Everything that uses the Supabase client.
    public struct Backend {
        /// For the APIs the UI calls itself. Nil in tests.
        public var client: SupabaseClient?
        public var authService: AuthService?
        public var auth: any SessionAuth
        public var sync: any SyncRemote
        public var photos: any PhotoStorage
        public var nutrition: any NutritionResolving
        public var reconcile: @Sendable () async -> Bool
        public var deleteAccount: @Sendable (_ appleCode: String?) async throws -> Void
        /// Nil when the count is unknown.
        public var freeEntries: @Sendable () async throws -> FreeEntries? = { nil }
    }

    public struct Dependencies {
        public var importRN: @MainActor (ModelContainer, UserDefaults) throws -> Void
        /// Called once, after the import.
        public var makeBackend: @MainActor () -> Backend
        public var stores: UserStores
        /// State of the device, not of a user.
        public var deviceDefaults: UserDefaults
        public var revenueCatKey: String
        public var purchases: any PurchasesClient
        public var health: HealthClient
        public var photoStore: PhotoStore
        public var reminders: ReminderScheduler
        public var forgetGoogleAccount: @MainActor () -> Void
        public var network: any NetworkMonitoring
        public var sleep: @Sendable (Duration) async throws -> Void
    }
}

extension AppSession.Dependencies {
    @MainActor public static func live(_ config: NoteCalConfig) -> Self {
        Self(
            importRN: { container, defaults in _ = try MMKVImporter(container: container, defaults: defaults).run() },
            makeBackend: { .live(config) },
            stores: UserStores(), deviceDefaults: .standard, revenueCatKey: config.revenueCatKey,
            purchases: RevenueCatPurchasesClient(), health: HealthClient(), photoStore: PhotoStore(), reminders: ReminderScheduler(),
            forgetGoogleAccount: { GIDSignIn.sharedInstance.signOut() },
            network: SystemNetworkMonitor(), sleep: { try await Task.sleep(for: $0) }
        )
    }
}

extension AppSession.Backend {
    @MainActor static func live(_ config: NoteCalConfig) -> Self {
        let client = SupabaseProvider.makeClient(config: config, authStorage: KeychainAuthStorage())
        let service = AuthService(client: client)
        return Self(
            client: client, authService: service, auth: SupabaseSessionAuth(client: client, service: service),
            sync: SupabaseSyncRemote(client: client), photos: SupabasePhotoStorage(client: client), nutrition: NutritionAPI(client: client),
            reconcile: { await ReconcileAPI(client: client).reconcile() },
            deleteAccount: { try await AccountAPI(client: client).deleteAccount(appleCode: $0) },
            freeEntries: { try await FreeEntriesAPI(client: client).status() }
        )
    }
}

private struct SupabaseSessionAuth: SessionAuth {
    let client: SupabaseClient
    let service: AuthService

    var currentUser: User? { client.auth.currentUser }

    var changes: AsyncStream<Void> {
        let source = service.authStateChanges
        return AsyncStream { continuation in
            let task = Task {
                for await _ in source { continuation.yield() }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func signOut() async throws { try await service.signOut() }
}
