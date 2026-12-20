import Foundation
import MMKV
import NoteCalCore
import os
import Supabase
import SwiftData

public enum MMKVImportError: Error, Equatable {
    case missingEncryptionKey
    case unreadableStore
}

/// Moves an upgrading RN user's data into the Swift stores. Run before creating any Supabase client.
/// A thrown error leaves the import pending, so the next launch retries it.
@MainActor public struct MMKVImporter {
    public enum Outcome: Equatable, Sendable {
        case alreadyCompleted, nothingToImport
        case imported(skipped: Int)
    }

    private static let logger = Logger(subsystem: "NoteCal", category: "migration")
    static let completedKey = "mmkv-import-completed"
    static let extrasCompletedKey = "mmkv-import-extras-completed"
    static let instanceID = "note-cal"
    static let encryptionKeyID = "notecal-mmkv-enc-key"
    private static let snapshotLifetimeMs: Double = 30 * 24 * 60 * 60 * 1000
    static let sessionKeyID = "sb-jfvmhxhzpaoauwsuxrep-auth-token"

    private let container: ModelContainer
    private let defaults: UserDefaults
    private let stores: UserStores
    private let directory: URL
    private let keychain: any RNKeychainReading
    private let authStorage: any AuthLocalStorage

    public init(container: ModelContainer, defaults: UserDefaults = .standard, stores: UserStores = UserStores(),
                directory: URL = .documentsDirectory.appending(path: "mmkv"),
                keychain: any RNKeychainReading = ExpoSecureStoreReader(),
                authStorage: any AuthLocalStorage = KeychainAuthStorage()) {
        (self.container, self.defaults, self.stores, self.directory) = (container, defaults, stores, directory)
        (self.keychain, self.authStorage) = (keychain, authStorage)
    }

    public func run() throws -> Outcome {
        if defaults.bool(forKey: Self.completedKey) {
            // The user's data is already in, so a failure here must not block the launch. The next one retries.
            do { try importMissedExtras() } catch { Self.logger.error("Extras import failed: \(error)") }
            return .alreadyCompleted
        }
        // Keychain items outlive an uninstall, so without the file any RN session is a stale leftover.
        guard storeExists else {
            markCompleted()
            return .nothingToImport
        }
        let values = try readValues()
        let session = try keychain.value(forKey: Self.sessionKeyID)

        // First, because an unreadable live state must not cost the signed-out users their data.
        var skipped = 0
        for user in values.signedOutUsers { skipped += try importSignedOut(user, values) }
        var state = try values.live.storage.map(RNState.init(storage:)) ?? RNState()
        try importUser(values.live, values, from: &state, to: container, defaults)
        // A session already here is newer: refresh tokens rotate, so the RN copy would be dead.
        if let session, try authStorage.retrieve(key: KeychainAuthStorage.sessionKey) == nil {
            try authStorage.store(key: KeychainAuthStorage.sessionKey, value: session)
        }
        markCompleted()
        return .imported(skipped: skipped + state.skipped)
    }

    private var storeExists: Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: Self.instanceID).path)
    }

    private func markCompleted() {
        defaults.set(true, forKey: Self.completedKey)
        defaults.set(true, forKey: Self.extrasCompletedKey)
    }

    private func importMissedExtras() throws {
        if defaults.bool(forKey: Self.extrasCompletedKey) { return }
        if storeExists {
            var state = RNState()
            try readValues().extras.save(to: defaults, state: &state)
        }
        defaults.set(true, forKey: Self.extrasCompletedKey)
    }

    private struct RNUser {
        var id, storage, dirty, lastPull: String?
    }

    private struct Values {
        var live: RNUser
        var signedOutUsers: [RNUser]
        var clearedAtMs: Double
        var extras: RNExtras
    }

    private func readValues() throws -> Values {
        guard let key = try keychain.value(forKey: Self.encryptionKeyID) else { throw MMKVImportError.missingEncryptionKey }
        MMKV.initialize(rootDir: directory.path, logLevel: .warning)
        guard let mmkv = MMKV(mmapID: Self.instanceID, cryptKey: key, rootPath: directory.path,
                              mode: .readOnly, expectedCapacity: 0) else { throw MMKVImportError.unreadableStore }
        defer { mmkv.close() }
        let storage = mmkv.string(forKey: "note-cal-storage")
        // A wrong key or failed checksum loads without an error. RN writes this key on every state change.
        if storage == nil, mmkv.actualSize() > 0 { throw MMKVImportError.unreadableStore }
        let live = RNUser(id: mmkv.string(forKey: "last-signed-in-user-id"), storage: storage,
                          dirty: mmkv.string(forKey: "sync-dirty"), lastPull: mmkv.string(forKey: "sync-last-pull"))
        return Values(live: live, signedOutUsers: Self.signedOutUsers(in: mmkv, except: live.id),
                      clearedAtMs: mmkv.double(forKey: "recently-logged-cleared-at"), extras: RNExtras(mmkv))
    }

    private static func signedOutUsers(in mmkv: MMKV, except liveID: String?) -> [RNUser] {
        let prefix = "user-snapshot:"
        return mmkv.allKeys().compactMap { $0 as? String }.filter { $0.hasPrefix(prefix) }.compactMap { key in
            let id = String(key.dropFirst(prefix.count))
            guard id != liveID, !isExpired(signedOutAtMs: mmkv.string(forKey: "user-snapshot-ts:\(id)")) else { return nil }
            return RNUser(id: id, storage: mmkv.string(forKey: key), dirty: mmkv.string(forKey: "user-sync-dirty:\(id)"),
                          lastPull: mmkv.string(forKey: "user-sync-pull:\(id)"))
        }
    }

    /// As in RN, a snapshot from before the stamps existed is fresh.
    private static func isExpired(signedOutAtMs stamp: String?) -> Bool {
        guard let stamp, !stamp.isEmpty else { return false }
        guard let signedOutAtMs = Double(stamp), signedOutAtMs.isFinite else { return true }
        return Date.now.timeIntervalSince1970 * 1000 - signedOutAtMs > snapshotLifetimeMs
    }

    /// Returns the number of skipped values.
    private func importSignedOut(_ user: RNUser, _ values: Values) throws -> Int {
        guard let id = user.id, let storage = user.storage else { return 0 }
        guard var state = try? RNState(storage: storage) else {
            Self.logger.error("Skipped an unreadable user snapshot")
            return 1
        }
        try stores.create(id.lowercased()) { try importUser(user, values, from: &state, to: $0, $1) }
        return state.skipped
    }

    private func importUser(_ user: RNUser, _ values: Values, from state: inout RNState,
                            to container: ModelContainer, _ defaults: UserDefaults) throws {
        try importRecords(from: &state, to: container)
        try importSettings(from: &state, clearedAtMs: values.clearedAtMs, to: defaults)
        try importSyncState(from: &state, user, to: defaults)
        // RN keeps the extras per device, so every user gets them.
        values.extras.save(to: defaults, state: &state)
    }

    private func importRecords(from state: inout RNState, to container: ModelContainer) throws {
        let context = ModelContext(container)
        state.list(Entry.self, "entries", itemsOf: FoodItem.self)?.forEach { context.insert(FoodEntryRecord($0)) }
        state.list(Document.self, "documents")?.forEach { context.insert(DocumentRecord($0)) }
        state.list(SavedEntry.self, "savedEntries", itemsOf: FoodItem.self)?.forEach { context.insert(SavedEntryRecord($0)) }
        state.list(CustomMeal.self, "customMeals", itemsOf: CustomMealItem.self)?.forEach { context.insert(CustomMealRecord($0)) }
        state.list(WeightEntry.self, "weightEntries")?.forEach { context.insert(WeightEntryRecord($0)) }
        if let goals = state.value(UserGoals.self, "goals") { context.insert(GoalsRecord(goals)) }
        try context.save()
    }

    private func importSettings(from state: inout RNState, clearedAtMs: Double, to defaults: UserDefaults) throws {
        var settings = AppSettings()
        settings.preferredUnits = state.value(UnitSystem.self, "preferredUnits") ?? settings.preferredUnits
        settings.entryMode = state.value(EntryMode.self, "entryMode") ?? settings.entryMode
        settings.enterOnlyMode = state.value(Bool.self, "enterOnlyMode") ?? settings.enterOnlyMode
        settings.notificationsEnabled = state.value(Bool.self, "notificationsEnabled") ?? settings.notificationsEnabled
        settings.mealReminders = state.list(MealReminder.self, "mealReminders") ?? settings.mealReminders
        settings.pendingPaywallAfterAuth = state.value(Bool.self, "pendingPaywallAfterAuth") ?? settings.pendingPaywallAfterAuth
        settings.profile = state.value(UserProfile.self, "profile")
        if clearedAtMs > 0 { settings.recentlyLoggedClearedAt = Date(timeIntervalSince1970: clearedAtMs / 1000) }
        try settings.save(to: defaults)
    }

    private func importSyncState(from state: inout RNState, _ user: RNUser, to defaults: UserDefaults) throws {
        var sync = SyncState()
        sync.dirty = state.decode(DirtySet.self, json: user.dirty, "sync-dirty") ?? sync.dirty
        sync.lastPull = state.decode(Date.self, user.lastPull, "sync-last-pull")
        sync.lastSignedInUserID = user.id
        try sync.save(to: defaults)
    }
}
