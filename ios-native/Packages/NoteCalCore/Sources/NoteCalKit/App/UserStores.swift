import Foundation
import NoteCalCore
import SwiftData

/// One SwiftData file and one UserDefaults suite per user. A nil id is the signed-out, anonymous store.
@MainActor public struct UserStores {
    private static let readyKey = "store-ready"

    private let directory: URL
    private let suitePrefix: String

    public init(directory: URL = .applicationSupportDirectory.appending(path: "stores"), suitePrefix: String = "notecal.store") {
        (self.directory, self.suitePrefix) = (directory, suitePrefix)
    }

    public func defaults(for id: String?) -> sending UserDefaults {
        // Nil only for the app's own bundle id or the global domain.
        UserDefaults(suiteName: suite(id))!
    }

    /// Opening a user's store for the first time adopts the anonymous data. Any later sign-in discards it, as in RN.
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
            // Set last, so a crash before this point repeats the adoption.
            domain[Self.readyKey] = true
            UserDefaults.standard.setPersistentDomain(domain, forName: suite(id))
        }
        if let anonymous { try Self.eraseRecords(in: anonymous) }
        UserDefaults.standard.removePersistentDomain(forName: suite(nil))
        return container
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
    }

    func delete(_ id: String) throws {
        UserDefaults.standard.removePersistentDomain(forName: suite(id))
        // Also matches SQLite's -wal and -shm files.
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where file.lastPathComponent.hasPrefix(url(id).lastPathComponent) {
            try FileManager.default.removeItem(at: file)
        }
    }

    private func suite(_ id: String?) -> String { "\(suitePrefix).\(id ?? "anonymous")" }

    private func url(_ id: String?) -> URL { directory.appending(path: "\(id ?? "anonymous").store") }

    private func isReady(_ id: String?) -> Bool { defaults(for: id).bool(forKey: Self.readyKey) }

    private func makeContainer(_ id: String?) throws -> ModelContainer {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try NoteCalStore.makeContainer(ModelConfiguration(url: url(id)))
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
