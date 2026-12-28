import Foundation
import NoteCalCore
import SwiftData

/// One SwiftData file and one UserDefaults suite per user. A nil id is the signed-out, anonymous store.
@MainActor public struct UserStores {
    static let lastUsedKey = "store-last-used"
    static let unusedLifetime: TimeInterval = 30 * 24 * 60 * 60
    private static let readyKey = "store-ready"
    private static let anonymousName = "anonymous"

    private let directory: URL
    private let suitePrefix: String
    private let now: @MainActor () -> Date

    public init(directory: URL = .applicationSupportDirectory.appending(path: "stores"), suitePrefix: String = "notecal.store",
                now: @escaping @MainActor () -> Date = { .now }) {
        (self.directory, self.suitePrefix, self.now) = (directory, suitePrefix, now)
    }

    public func defaults(for id: String?) -> sending UserDefaults {
        // Nil only for the app's own bundle id or the global domain.
        UserDefaults(suiteName: suite(id))!
    }

    /// Opening a user's store for the first time adopts the anonymous data. Any later sign-in discards it except the Health settings, as in RN.
    func open(_ id: String?) throws -> ModelContainer {
        let container = try makeContainer(id)
        guard let id else {
            defaults(for: nil).set(true, forKey: Self.readyKey)
            return container
        }
        let anonymous = isReady(nil) ? try makeContainer(nil) : nil
        if !isReady(id) {
            if let anonymous { try Self.copyRecords(from: anonymous, to: container) }
            var domain = UserDefaults.standard.persistentDomain(forName: suite(nil)) ?? [:]
            // An RN user who already synced has their server weights here too.
            if try SyncState.load(from: defaults(for: nil)).lastPull == nil {
                domain[AdoptedHealthWeights.heldKey] = try Self.healthWeightIDs(in: container)
            }
            // Set last, so a crash before this point repeats the adoption.
            domain[Self.readyKey] = true
            UserDefaults.standard.setPersistentDomain(domain, forName: suite(id))
        } else {
            try carryHealthSettings(to: id)
        }
        markUsed(id)
        if let anonymous { try Self.eraseRecords(in: anonymous) }
        UserDefaults.standard.removePersistentDomain(forName: suite(nil))
        return container
    }

    /// Fills the store of a user who has none yet. Unlike `open`, it leaves the anonymous data alone.
    func create(_ id: String, fill: (ModelContainer, UserDefaults) throws -> Void) throws {
        guard !isReady(id) else { return }
        let defaults = defaults(for: id)
        try fill(try makeContainer(id), defaults)
        // Set last, so a crash before this point repeats the fill.
        defaults.set(true, forKey: Self.readyKey)
    }

    /// RN keeps app preferences across a sign-out, but not the profile or a pending paywall.
    func carryPreferences(from id: String) throws {
        let (user, anonymous) = (defaults(for: id), defaults(for: nil))
        var settings = try AppSettings.load(from: user)
        settings.pendingPaywallAfterAuth = false
        try settings.save(to: user)
        settings.profile = nil
        try settings.save(to: anonymous)
        try HealthSettings.load(from: user).save(to: anonymous)
        markUsed(id)
    }

    func markUsed(_ id: String) { defaults(for: id).set(now(), forKey: Self.lastUsedKey) }

    /// Removes every other user's data that was not used for 30 days, as in RN.
    func purgeUnused(except currentID: String?) throws {
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) where file.pathExtension == "store" {
            let id = file.deletingPathExtension().lastPathComponent
            guard id != Self.anonymousName, id != currentID else { continue }
            guard let lastUsed = defaults(for: id).object(forKey: Self.lastUsedKey) as? Date else {
                markUsed(id)
                continue
            }
            if now().timeIntervalSince(lastUsed) > Self.unusedLifetime { try delete(id) }
        }
    }

    func delete(_ id: String) throws {
        UserDefaults.standard.removePersistentDomain(forName: suite(id))
        // Also matches SQLite's -wal and -shm files.
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where file.lastPathComponent.hasPrefix(url(id).lastPathComponent) {
            try FileManager.default.removeItem(at: file)
        }
    }

    private func suite(_ id: String?) -> String { "\(suitePrefix).\(id ?? Self.anonymousName)" }

    private func url(_ id: String?) -> URL { directory.appending(path: "\(id ?? Self.anonymousName).store") }

    private func isReady(_ id: String?) -> Bool { defaults(for: id).bool(forKey: Self.readyKey) }

    private func makeContainer(_ id: String?) throws -> ModelContainer {
        try FileManager.default.createDirectoryExcludedFromBackup(at: directory)
        // A restored backup has the settings but not the store, so the next sync must fetch everything.
        if let id, !FileManager.default.fileExists(atPath: url(id).path) { defaults(for: id).removeObject(forKey: SyncState.key) }
        return try NoteCalStore.makeContainer(ModelConfiguration(url: url(id)))
    }

    /// RN keeps these settings per device, so the latest choice on this device wins.
    private func carryHealthSettings(to id: String) throws {
        let (anonymous, user) = (defaults(for: nil), defaults(for: id))
        guard anonymous.data(forKey: HealthSettings.key) != nil else { return }
        var settings = try HealthSettings.load(from: anonymous)
        // Weights pulled while signed out are discarded, so this user must pull them again.
        settings.lastHealthPull = try HealthSettings.load(from: user).lastHealthPull
        try settings.save(to: user)
        if !settings.healthEnabled { try HealthDirtyStore(defaults: user).update { $0 = HealthDirtyState() } }
    }

    private static func copyRecords(from source: ModelContainer, to target: ModelContainer) throws {
        let (source, target) = (ModelContext(source), ModelContext(target))
        func copy<Record: PersistentModel>(_ duplicate: (Record) -> Record) throws {
            try source.fetch(FetchDescriptor<Record>()).forEach { target.insert(duplicate($0)) }
        }
        try copy { FoodEntryRecord($0.value) }
        try copy { DocumentRecord($0.value) }
        try copy { SavedEntryRecord($0.value) }
        try copy { CustomMealRecord($0.value) }
        try copy { WeightEntryRecord($0.value) }
        try copy { GoalsRecord($0.value) }
        try target.save()
    }

    private static func healthWeightIDs(in container: ModelContainer) throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<WeightEntryRecord>()).filter { $0.source == .health }.map(\.id)
    }

    private static func eraseRecords(in container: ModelContainer) throws {
        let context = ModelContext(container)
        try context.delete(model: FoodEntryRecord.self)
        try context.delete(model: DocumentRecord.self)
        try context.delete(model: SavedEntryRecord.self)
        try context.delete(model: CustomMealRecord.self)
        try context.delete(model: WeightEntryRecord.self)
        try context.delete(model: GoalsRecord.self)
        try context.save()
    }
}
