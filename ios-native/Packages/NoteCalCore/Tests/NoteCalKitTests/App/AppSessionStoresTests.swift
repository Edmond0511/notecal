import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let date = Date(timeIntervalSince1970: 1_768_465_800)

@MainActor func saveDocument(_ text: String, in container: ModelContainer) throws {
    let context = ModelContext(container)
    context.insert(DocumentRecord(Document(date: "20260115", content: text, lastModified: date)))
    try context.save()
}

@MainActor func documents(in container: ModelContainer) throws -> [String] {
    try ModelContext(container).fetch(FetchDescriptor<DocumentRecord>()).map(\.content)
}

/// Reads from disk, because a URL caches its resource values.
func isExcludedFromBackup(_ url: URL) throws -> Bool {
    try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
}

@MainActor final class FakeDate {
    var now = Date.now
    func advance(days: Double) { now += days * 24 * 60 * 60 }
}

/// Stores in a temporary directory, removed with their UserDefaults suites.
@MainActor final class TemporaryStores {
    private let name = "AppSessionTests-\(UUID().uuidString)"
    let directory: URL
    let stores: UserStores
    let clock = FakeDate()

    init() {
        directory = .temporaryDirectory.appending(path: name)
        stores = UserStores(directory: directory, suitePrefix: name) { [clock] in clock.now }
    }

    deinit {
        for id in ["anonymous", "a", "b", userA, userB] { UserDefaults.standard.removePersistentDomain(forName: "\(name).\(id)") }
        try? FileManager.default.removeItem(at: directory)
    }

    func suite(_ id: String) -> String { "\(name).\(id)" }

    func files() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".store") })
    }
}

let userA = "aaaaaaaa-0000-0000-0000-000000000000", userB = "bbbbbbbb-0000-0000-0000-000000000000"

@MainActor struct AppSessionStoresTests {
    private let temporary = TemporaryStores()
    private var stores: UserStores { temporary.stores }

    private func setUnits(_ units: UnitSystem, for id: String?) throws {
        var settings = AppSettings()
        settings.preferredUnits = units
        (settings.profile, settings.pendingPaywallAfterAuth) = (UserProfile(firstName: "Sam", lastName: "Lee"), true)
        try settings.save(to: stores.defaults(for: id))
    }

    private func settings(_ id: String?) throws -> AppSettings { try AppSettings.load(from: stores.defaults(for: id)) }

    @Test func firstSignInAdoptsEveryAnonymousRecordAndTheSettings() throws {
        let macros = Macros(kcal: 1, protein: 1, fat: 1, carbs: 1)
        let input = UserGoalsInput(sex: .female, age: 30, heightCm: 165, weightKg: 60, activityLevel: .light, goalType: .maintain)
        let context = ModelContext(try stores.open(nil))
        context.insert(FoodEntryRecord(Entry(id: "e", date: "20260115", rawText: "egg", status: .ok, items: [], createdAt: date, updatedAt: date)))
        context.insert(DocumentRecord(Document(date: "20260115", content: "egg", lastModified: date)))
        context.insert(SavedEntryRecord(SavedEntry(id: "s", rawText: "egg", items: [], totalKcal: 1, createdAt: date, lastUsedAt: date, usageCount: 1)))
        context.insert(CustomMealRecord(CustomMeal(id: "m", name: "egg", items: [], totalMacros: macros, createdAt: date, updatedAt: date,
                                                   lastUsedAt: date, usageCount: 1)))
        context.insert(WeightEntryRecord(WeightEntry(id: "w", date: "20260115", weightKg: 60, createdAt: date, source: .health, healthSampleId: "h")))
        context.insert(GoalsRecord(UserGoals(input: input, bmr: 1, tdee: 1, targetKcal: 1800, targetProtein: 1, targetFat: 1, targetCarbs: 1,
                                             createdAt: date, updatedAt: date)))
        try context.save()
        try setUnits(.imperial, for: nil)

        let adopted = ModelContext(try stores.open("a"))
        #expect(try adopted.fetch(FetchDescriptor<FoodEntryRecord>()).map(\.id) == ["e"])
        #expect(try adopted.fetch(FetchDescriptor<DocumentRecord>()).map(\.content) == ["egg"])
        #expect(try adopted.fetch(FetchDescriptor<SavedEntryRecord>()).map(\.id) == ["s"])
        #expect(try adopted.fetch(FetchDescriptor<CustomMealRecord>()).map(\.id) == ["m"])
        #expect(try adopted.fetch(FetchDescriptor<WeightEntryRecord>()).map(\.healthSampleId) == ["h"])
        #expect(try adopted.fetch(FetchDescriptor<GoalsRecord>()).map(\.targetKcal) == [1800])
        #expect(try settings("a").preferredUnits == .imperial && settings("a").pendingPaywallAfterAuth)
        #expect(try settings(nil) == AppSettings())
        #expect(try documents(in: stores.open(nil)).isEmpty)
    }

    @Test func returningUserKeepsTheirDataAndDiscardsTheAnonymousData() throws {
        try saveDocument("a", in: stores.open("a"))
        try saveDocument("signed out", in: stores.open(nil))
        try setUnits(.imperial, for: nil)
        #expect(try documents(in: stores.open("a")) == ["a"])
        #expect(try settings("a").preferredUnits == .metric)
        #expect(try documents(in: stores.open("b")).isEmpty)
    }

    @Test func preferencesCarryOverWithoutTheProfileOrPendingPaywall() throws {
        _ = try stores.open("a")
        try setUnits(.imperial, for: "a")
        var health = HealthSettings()
        health.healthEnabled = true
        try health.save(to: stores.defaults(for: "a"))
        try stores.carryPreferences(from: "a")
        _ = try stores.open("b")
        #expect(try settings("b").preferredUnits == .imperial)
        #expect(try settings("b").profile == nil && !settings("b").pendingPaywallAfterAuth)
        #expect(try HealthSettings.load(from: stores.defaults(for: "b")).healthEnabled)
        #expect(try settings("a").profile != nil && !settings("a").pendingPaywallAfterAuth)
    }

    @Test(arguments: [nil, "a"]) func storesStayOutOfBackups(id: String?) throws {
        try FileManager.default.createDirectory(at: temporary.directory, withIntermediateDirectories: true)
        #expect(try !isExcludedFromBackup(temporary.directory))
        _ = try stores.open(id)
        #expect(try isExcludedFromBackup(temporary.directory))
    }

    @Test func deleteRemovesOnlyThatUser() throws {
        try saveDocument("a", in: stores.open("a"))
        try saveDocument("b", in: stores.open("b"))
        try setUnits(.imperial, for: "a")
        try setUnits(.imperial, for: "b")
        try stores.delete("a")
        #expect(try temporary.files() == ["b.store"])
        #expect(try settings("a") == AppSettings() && settings("b").preferredUnits == .imperial)
        #expect(try documents(in: stores.open("a")).isEmpty)
    }
}
