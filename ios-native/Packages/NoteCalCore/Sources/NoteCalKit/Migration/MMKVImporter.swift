import Foundation
import MMKV
import NoteCalCore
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

    static let completedKey = "mmkv-import-completed"
    static let instanceID = "note-cal"
    static let encryptionKeyID = "notecal-mmkv-enc-key"
    static let sessionKeyID = "sb-jfvmhxhzpaoauwsuxrep-auth-token"

    private let container: ModelContainer
    private let defaults: UserDefaults
    private let directory: URL
    private let keychain: any RNKeychainReading
    private let authStorage: any AuthLocalStorage

    public init(container: ModelContainer, defaults: UserDefaults = .standard,
                directory: URL = .documentsDirectory.appending(path: "mmkv"),
                keychain: any RNKeychainReading = ExpoSecureStoreReader(),
                authStorage: any AuthLocalStorage = KeychainAuthStorage()) {
        (self.container, self.defaults, self.directory) = (container, defaults, directory)
        (self.keychain, self.authStorage) = (keychain, authStorage)
    }

    public func run() throws -> Outcome {
        if defaults.bool(forKey: Self.completedKey) { return .alreadyCompleted }
        // Keychain items outlive an uninstall, so without the file any RN session is a stale leftover.
        guard FileManager.default.fileExists(atPath: directory.appending(path: Self.instanceID).path) else {
            defaults.set(true, forKey: Self.completedKey)
            return .nothingToImport
        }
        guard let key = try keychain.value(forKey: Self.encryptionKeyID) else { throw MMKVImportError.missingEncryptionKey }
        let session = try keychain.value(forKey: Self.sessionKeyID)
        let values = try readValues(key: key)

        var state = try values.storage.map(RNState.init(storage:)) ?? RNState()
        try importRecords(from: &state)
        try importSettings(from: &state, clearedAtMs: values.clearedAtMs)
        try importSyncState(from: &state, values)
        // A session already here is newer: refresh tokens rotate, so the RN copy would be dead.
        if let session, try authStorage.retrieve(key: KeychainAuthStorage.sessionKey) == nil {
            try authStorage.store(key: KeychainAuthStorage.sessionKey, value: session)
        }
        defaults.set(true, forKey: Self.completedKey)
        return .imported(skipped: state.skipped)
    }

    private struct Values {
        var storage, dirty, lastPull, lastUserID: String?
        var clearedAtMs: Double
    }

    private func readValues(key: Data) throws -> Values {
        MMKV.initialize(rootDir: directory.path, logLevel: .warning)
        guard let mmkv = MMKV(mmapID: Self.instanceID, cryptKey: key, rootPath: directory.path,
                              mode: .readOnly, expectedCapacity: 0) else { throw MMKVImportError.unreadableStore }
        defer { mmkv.close() }
        let storage = mmkv.string(forKey: "note-cal-storage")
        // A wrong key or failed checksum loads without an error. RN writes this key on every state change.
        if storage == nil, mmkv.actualSize() > 0 { throw MMKVImportError.unreadableStore }
        return Values(storage: storage, dirty: mmkv.string(forKey: "sync-dirty"),
                      lastPull: mmkv.string(forKey: "sync-last-pull"), lastUserID: mmkv.string(forKey: "last-signed-in-user-id"),
                      clearedAtMs: mmkv.double(forKey: "recently-logged-cleared-at"))
    }

    private func importRecords(from state: inout RNState) throws {
        let context = ModelContext(container)
        state.list(Entry.self, "entries", itemsOf: FoodItem.self)?.forEach { context.insert(FoodEntryRecord($0)) }
        state.list(Document.self, "documents")?.forEach { context.insert(DocumentRecord($0)) }
        state.list(SavedEntry.self, "savedEntries", itemsOf: FoodItem.self)?.forEach { context.insert(SavedEntryRecord($0)) }
        state.list(CustomMeal.self, "customMeals", itemsOf: CustomMealItem.self)?.forEach { context.insert(CustomMealRecord($0)) }
        state.list(WeightEntry.self, "weightEntries")?.forEach { context.insert(WeightEntryRecord($0)) }
        if let goals = state.value(UserGoals.self, "goals") { context.insert(GoalsRecord(goals)) }
        try context.save()
    }

    private func importSettings(from state: inout RNState, clearedAtMs: Double) throws {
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

    private func importSyncState(from state: inout RNState, _ values: Values) throws {
        var sync = SyncState()
        if let dirty = values.dirty {
            let json = try? JSONSerialization.jsonObject(with: Data(dirty.utf8))
            sync.dirty = state.decode(DirtySet.self, json ?? dirty, "sync-dirty") ?? sync.dirty
        }
        sync.lastPull = state.decode(Date.self, values.lastPull, "sync-last-pull")
        sync.lastSignedInUserID = values.lastUserID
        try sync.save(to: defaults)
    }
}
