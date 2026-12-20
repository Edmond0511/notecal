import Foundation
import MMKV
import NoteCalCore
import os
import Supabase
import SwiftData
import Testing
@testable import NoteCalKit

@MainActor @Suite final class MigrationTests {
    private static let key = "0123456789abcdef"
    private let suite = "MigrationTests-\(UUID().uuidString)"
    private let directory: URL
    private let defaults: UserDefaults
    private let container: ModelContainer
    private let auth = MemoryStorage()
    private let temporary = TemporaryStores()
    private let keychain = MemoryStorage([MMKVImporter.encryptionKeyID: key, MMKVImporter.sessionKeyID: RNStoreFixture.session])

    init() throws {
        directory = .temporaryDirectory.appending(path: suite)
        defaults = try #require(UserDefaults(suiteName: suite))
        container = try NoteCalStore.makeContainer(inMemory: true)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeRN(_ strings: [String: String], numbers: [String: Double] = [:]) throws {
        MMKV.initialize(rootDir: directory.path, logLevel: .warning)
        let mmkv = try #require(MMKV(mmapID: "note-cal", cryptKey: Data(Self.key.utf8), rootPath: directory.path))
        for (key, value) in strings { mmkv.set(value, forKey: key) }
        for (key, value) in numbers { mmkv.set(value, forKey: key) }
        mmkv.close()
    }

    private func run(keychain: MemoryStorage? = nil) throws -> MMKVImporter.Outcome {
        try MMKVImporter(container: container, defaults: defaults, stores: temporary.stores, directory: directory,
                         keychain: keychain ?? self.keychain, authStorage: auth).run()
    }

    private func fetch<T: PersistentModel>(_ type: T.Type) throws -> [T] { try ModelContext(container).fetch(FetchDescriptor<T>()) }

    /// Nil marks the subdirectory MMKV creates.
    private func files() throws -> [String: Data?] {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        return Dictionary(uniqueKeysWithValues: names.map { ($0, try? Data(contentsOf: directory.appending(path: $0))) })
    }

    private struct Store: Decodable {
        struct State: Decodable {
            var entries: [Entry]
            var documents: [Document]
            var savedEntries: [SavedEntry]
            var customMeals: [CustomMeal]
            var weightEntries: [WeightEntry]
            var goals: UserGoals
        }
        var state: State
    }

    @Test func importsEveryFieldAndLeavesTheRNDataUntouched() throws {
        try writeRN(["note-cal-storage": RNStoreFixture.v9, "sync-dirty": RNStoreFixture.dirty,
                     "sync-last-pull": "2026-01-15T08:00:00.123Z", "last-signed-in-user-id": "user-1"], 
                    numbers: ["recently-logged-cleared-at": 1_768_465_800_000])
        let (filesBefore, keychainBefore) = (try files(), keychain.contents)
        #expect(try run() == .imported(skipped: 0))

        let expected = try NoteCalJSON.decoder.decode(Store.self, from: Data(RNStoreFixture.v9.utf8)).state
        #expect(try fetch(FoodEntryRecord.self).map(\.value).sorted { $0.id < $1.id } == expected.entries)
        #expect(try fetch(DocumentRecord.self).map(\.value) == expected.documents)
        #expect(try fetch(SavedEntryRecord.self).map(\.value) == expected.savedEntries)
        #expect(try fetch(CustomMealRecord.self).map(\.value) == expected.customMeals)
        #expect(try fetch(WeightEntryRecord.self).map(\.value).sorted { $0.id > $1.id } == expected.weightEntries)
        #expect(try fetch(GoalsRecord.self).map(\.value) == [expected.goals])
        #expect(expected.goals.manualTargets == ManualTargets(kcal: 2100, water: 2500))

        var settings = AppSettings()
        (settings.preferredUnits, settings.entryMode, settings.enterOnlyMode) = (.imperial, .dash, true)
        (settings.notificationsEnabled, settings.pendingPaywallAfterAuth) = (true, true)
        settings.mealReminders = [MealReminder(id: "5", name: "Snack", time: "15:30", enabled: false, isDefault: false)]
        settings.profile = UserProfile(firstName: "Sam", lastName: "Lee")
        settings.recentlyLoggedClearedAt = Date(timeIntervalSince1970: 1_768_465_800)
        #expect(try AppSettings.load(from: defaults) == settings)

        let sync = try SyncState.load(from: defaults)
        #expect(sync.dirty == (try JSONDecoder().decode(DirtySet.self, from: Data(RNStoreFixture.dirty.utf8))))
        #expect(sync.dirty.weight_entries == ["w1"] && sync.lastSignedInUserID == "user-1")
        #expect(abs(try #require(sync.lastPull).timeIntervalSince1970 - 1_768_464_000.123) < 0.001)
        #expect(auth.contents == [KeychainAuthStorage.sessionKey: Data(RNStoreFixture.session.utf8)])

        #expect(try files() == filesBefore)
        #expect(keychain.contents == keychainBefore)
    }

    @Test func migratesV8WaterToMlAndDefaultsMissingSettings() throws {
        try writeRN(["note-cal-storage": RNStoreFixture.v8])
        #expect(try run() == .imported(skipped: 0))
        let items = try #require(try fetch(FoodEntryRecord.self).first).items
        #expect(items.map(\.macros.water) == [1500, 240])
        #expect(items.map(\.qty) == [1500, 1] && items.map(\.unit) == ["mL", "bowl"])
        #expect(try fetch(GoalsRecord.self).first?.manualTargets?.water == 2250)
        #expect(try AppSettings.load(from: defaults) == AppSettings())
        #expect(try SyncState.load(from: defaults) == SyncState())
    }

    @Test func skipsCorruptValuesAndKeepsTheRest() throws {
        try writeRN(["note-cal-storage": RNStoreFixture.corrupt, "sync-dirty": "{", "last-signed-in-user-id": "user-1"])
        // Two entries, one food item, the units and the dirty set.
        #expect(try run() == .imported(skipped: 5))
        let entries = try fetch(FoodEntryRecord.self)
        #expect(entries.map(\.id) == ["old"] && entries.first?.items.map(\.id) == ["old-0"])
        #expect(entries.first?.items.first?.citations == [] && entries.first?.items.first?.reasoning?.assumptions == [])
        let settings = try AppSettings.load(from: defaults)
        #expect(settings.preferredUnits == .metric && settings.entryMode == .dash)
        #expect(try SyncState.load(from: defaults).lastSignedInUserID == "user-1")
    }

    @Test func runsOnceAndRepeatsSafelyWhenInterrupted() throws {
        try writeRN(["note-cal-storage": RNStoreFixture.v9])
        _ = try run()
        defaults.removeObject(forKey: MMKVImporter.completedKey)
        auth.store(key: KeychainAuthStorage.sessionKey, value: Data("rotated".utf8))
        #expect(try run() == .imported(skipped: 0))
        #expect(try fetch(FoodEntryRecord.self).count == 2 && fetch(GoalsRecord.self).count == 1)
        #expect(auth.contents[KeychainAuthStorage.sessionKey] == Data("rotated".utf8))

        try container.mainContext.delete(model: FoodEntryRecord.self)
        try container.mainContext.save()
        #expect(try run() == .alreadyCompleted)
        #expect(try fetch(FoodEntryRecord.self).isEmpty)
    }

    private func writeRNWithExtras(_ overrides: [String: String] = [:], numbers: [String: Double] = RNStoreFixture.freeCalls) throws {
        let strings = RNStoreFixture.extras.merging(["note-cal-storage": RNStoreFixture.v9]) { $1 }
        try writeRN(strings.merging(overrides) { $1 }, numbers: numbers)
    }

    private func photos<T: Decodable>(_ type: T.Type, _ key: String) throws -> T {
        try NoteCalJSON.decoder.decode(type, from: try #require(defaults.data(forKey: key)))
    }

    private func expectImportedExtras() throws {
        let counter = FreeCallCounter(defaults: defaults)
        #expect(counter.used(userId: nil) == 1 && counter.used(userId: "user-1") == 3)
        #expect(try HealthDirtyStore(defaults: defaults).load() == HealthDirtyState(
            writes: HealthDirtySet(food_entries: ["1768465800000"], weight_entries: ["w1"]),
            deletes: HealthDirtySet(food_entries: ["gone"]), failures: ["1768465800000": 2]))
        let settings = try HealthSettings.load(from: defaults)
        #expect(settings.healthEnabled && !settings.pushNutritionEnabled && settings.weightSyncEnabled)
        #expect(settings.healthAuthRevoked && settings.defaultSourceHintDismissed)
        #expect(abs(try #require(settings.lastHealthPull).timeIntervalSince1970 - 1_768_465_800.123) < 0.001)
        #expect(try photos([PhotoUpload].self, PhotoSyncService.queueKey)
            == [PhotoUpload(localUri: "file:///a.jpg", entryId: "w1", photoIndex: 0, retryCount: 2)])
        #expect(try photos([String: String].self, PhotoSyncService.cacheMapKey) == ["user-1/w1/b.jpg": "file:///b.jpg"])
    }

    @Test func importsExtrasWithTheMainImport() throws {
        try writeRNWithExtras()
        let before = try files()
        #expect(try run() == .imported(skipped: 0))
        try expectImportedExtras()
        #expect(try files() == before)
    }

    @Test func importsExtrasOnceAfterACompletedMainImport() throws {
        try writeRNWithExtras()
        defaults.set(true, forKey: MMKVImporter.completedKey)
        #expect(try run(keychain: MemoryStorage()) == .alreadyCompleted)
        #expect(!defaults.bool(forKey: MMKVImporter.extrasCompletedKey))

        #expect(try run() == .alreadyCompleted)
        try expectImportedExtras()
        #expect(try fetch(FoodEntryRecord.self).isEmpty && auth.contents.isEmpty)

        try HealthDirtyStore(defaults: defaults).update { $0 = HealthDirtyState() }
        #expect(try run() == .alreadyCompleted)
        #expect(try HealthDirtyStore(defaults: defaults).load() == HealthDirtyState())
    }

    @Test func lateExtrasKeepNewerSwiftValues() throws {
        try writeRNWithExtras()
        defaults.set(true, forKey: MMKVImporter.completedKey)
        defaults.set(2, forKey: "free-ai-calls:anon")
        try HealthSettings().save(to: defaults)
        try HealthDirtyStore(defaults: defaults).update {
            $0.deletes.food_entries = ["1768465800000"]
            $0.failures = ["1768465800000": 1]
        }
        #expect(try run() == .alreadyCompleted)
        #expect(FreeCallCounter(defaults: defaults).used(userId: nil) == 2)
        #expect(try HealthSettings.load(from: defaults) == HealthSettings())
        #expect(try HealthDirtyStore(defaults: defaults).load() == HealthDirtyState(
            writes: HealthDirtySet(weight_entries: ["w1"]),
            deletes: HealthDirtySet(food_entries: ["1768465800000", "gone"]), failures: ["1768465800000": 1]))
    }

    @Test func skipsCorruptExtrasAndKeepsTheRest() throws {
        try writeRNWithExtras(["health-dirty": "{", "health-failure-counts": "[]", "health-settings": #"{"lastHealthPull":"x"}"#],
                              numbers: ["free-ai-calls:anon": .nan, "free-ai-calls:user-1": 3])
        #expect(try run() == .imported(skipped: 4))
        #expect(FreeCallCounter(defaults: defaults).used(userId: nil) == 0)
        #expect(FreeCallCounter(defaults: defaults).used(userId: "user-1") == 3)
        #expect(try HealthDirtyStore(defaults: defaults).load() == HealthDirtyState(deletes: HealthDirtySet(food_entries: ["gone"])))
        #expect(try HealthSettings.load(from: defaults) == HealthSettings())
    }

    @Test func lateExtrasKeepExistingPhotoValues() throws {
        try writeRNWithExtras([
            "photo-upload-queue": #"[{"localUri":"file:///a.jpg","entryId":"w1","photoIndex":1,"retryCount":1},{"localUri":"file:///c.jpg","entryId":"w1","photoIndex":0,"retryCount":0}]"#,
            "photo-cache-map": #"{"u/w1/a.jpg":"file:///rn.jpg","u/w1/b.jpg":"file:///b.jpg"}"#,
        ])
        defaults.set(true, forKey: MMKVImporter.completedKey)
        let existing = PhotoUpload(localUri: "file:///a.jpg", entryId: "w1", photoIndex: 0)
        defaults.set(try NoteCalJSON.encoder.encode([existing]), forKey: PhotoSyncService.queueKey)
        defaults.set(try NoteCalJSON.encoder.encode(["u/w1/a.jpg": "file:///swift.jpg"]), forKey: PhotoSyncService.cacheMapKey)
        #expect(try run() == .alreadyCompleted)
        #expect(try photos([PhotoUpload].self, PhotoSyncService.queueKey)
            == [existing, PhotoUpload(localUri: "file:///c.jpg", entryId: "w1", photoIndex: 0)])
        #expect(try photos([String: String].self, PhotoSyncService.cacheMapKey)
            == ["u/w1/a.jpg": "file:///swift.jpg", "u/w1/b.jpg": "file:///b.jpg"])
    }

    @Test func dropsOnlyInvalidPhotoQueueItems() throws {
        try writeRNWithExtras(["photo-upload-queue":
            #"[{"localUri":"file:///x.jpg","entryId":"w1","photoIndex":0},7,{"localUri":"file:///a.jpg","entryId":"w1","photoIndex":1,"retryCount":0}]"#])
        #expect(try run() == .imported(skipped: 2))
        #expect(try photos([PhotoUpload].self, PhotoSyncService.queueKey)
            == [PhotoUpload(localUri: "file:///a.jpg", entryId: "w1", photoIndex: 1)])
    }

    @Test(arguments: ["{", "{}"]) func skipsACorruptPhotoQueue(json: String) throws {
        try writeRNWithExtras(["photo-upload-queue": json])
        #expect(try run() == .imported(skipped: 1))
        #expect(defaults.data(forKey: PhotoSyncService.queueKey) == nil)
        #expect(try photos([String: String].self, PhotoSyncService.cacheMapKey) == ["user-1/w1/b.jpg": "file:///b.jpg"])
    }

    @Test(arguments: ["{", "[]"]) func skipsACorruptPhotoCacheMap(json: String) throws {
        try writeRNWithExtras(["photo-cache-map": json])
        #expect(try run() == .imported(skipped: 1))
        #expect(defaults.data(forKey: PhotoSyncService.cacheMapKey) == nil)
        #expect(try photos([PhotoUpload].self, PhotoSyncService.queueKey).count == 1)
    }

    private func snapshot(of id: String, _ storage: String = RNStoreFixture.v8, signedOut: String? = "\(Date.now.timeIntervalSince1970 * 1000)") -> [String: String] {
        var strings = ["user-snapshot:\(id)": storage, "user-sync-dirty:\(id)": #"{"food_entries":["1"]}"#,
                       "user-sync-pull:\(id)": "2026-01-15T08:00:00.000Z"]
        strings["user-snapshot-ts:\(id)"] = signedOut
        return strings
    }

    private func entryIDs(_ id: String) throws -> [String] {
        try ModelContext(temporary.stores.open(id)).fetch(FetchDescriptor<FoodEntryRecord>()).map(\.id)
    }

    @Test func importsSignedOutUsersIntoTheirOwnStores() throws {
        try saveDocument("signed out", in: temporary.stores.open(nil))
        let snapshots = snapshot(of: userA).merging(snapshot(of: userB, RNStoreFixture.v9)) { $1 }
        try writeRNWithExtras(snapshots)
        let before = try files()
        #expect(try run() == .imported(skipped: 0))
        #expect(try files() == before)
        #expect(try documents(in: temporary.stores.open(nil)) == ["signed out"])

        let defaults = temporary.stores.defaults(for: userA)
        let sync = try SyncState.load(from: defaults)
        #expect(sync.dirty.food_entries == ["1"] && sync.lastPull == Date(timeIntervalSince1970: 1_768_464_000))
        #expect(try HealthSettings.load(from: defaults).healthEnabled)
        #expect(try AppSettings.load(from: temporary.stores.defaults(for: userB)).profile?.firstName == "Sam")
        #expect(try entryIDs(userA) == ["1"] && entryIDs(userB).count == 2)
        #expect(try documents(in: temporary.stores.open(userA)).isEmpty)
        #expect(try SyncState.load(from: temporary.stores.defaults(for: userA)) == sync)
    }

    /// As in RN: 30 days, no stamp counts as fresh, and an unreadable stamp as expired.
    @Test(arguments: [(29.0, true), (31.0, false)]) func skipsExpiredSnapshots(days: Double, isImported: Bool) throws {
        let signedOut = (Date.now.timeIntervalSince1970 - days * 24 * 60 * 60) * 1000
        try writeRN(snapshot(of: userA, signedOut: "\(Int(signedOut))").merging(["note-cal-storage": RNStoreFixture.v9]) { $1 })
        _ = try run()
        #expect(try entryIDs(userA) == (isImported ? ["1"] : []))
    }

    @Test(arguments: [(nil, true), ("soon", false)]) func snapshotsWithoutAValidStamp(stamp: String?, isImported: Bool) throws {
        try writeRN(snapshot(of: userA, signedOut: stamp).merging(["note-cal-storage": RNStoreFixture.v9]) { $1 })
        _ = try run()
        #expect(try entryIDs(userA) == (isImported ? ["1"] : []))
    }

    @Test func liveStateWinsOverTheActiveUsersSnapshot() throws {
        try writeRN(snapshot(of: userA).merging(["note-cal-storage": RNStoreFixture.v9, "last-signed-in-user-id": userA]) { $1 })
        #expect(try run() == .imported(skipped: 0))
        #expect(try fetch(FoodEntryRecord.self).count == 2)
        #expect(try entryIDs(userA).isEmpty)
    }

    @Test func aCorruptSnapshotDoesNotStopTheRest() throws {
        let snapshots = snapshot(of: userA, "{").merging(snapshot(of: userB)) { $1 }
        try writeRN(snapshots.merging(["note-cal-storage": RNStoreFixture.v9]) { $1 })
        #expect(try run() == .imported(skipped: 1))
        #expect(try fetch(FoodEntryRecord.self).count == 2)
        #expect(try temporary.files() == ["\(userB).store"])
        #expect(try entryIDs(userB) == ["1"])
    }

    @Test func aRepeatedImportKeepsNewerUserData() throws {
        try writeRN(snapshot(of: userA).merging(["note-cal-storage": "{"]) { $1 })
        #expect(throws: MMKVImportError.unreadableStore) { try run() }
        let context = ModelContext(try temporary.stores.open(userA))
        #expect(try context.fetchCount(FetchDescriptor<FoodEntryRecord>()) == 1)
        try context.delete(model: FoodEntryRecord.self)
        try context.save()
        #expect(throws: MMKVImportError.unreadableStore) { try run() }
        #expect(try entryIDs(userA).isEmpty)
    }

    @Test func freshInstallIgnoresALeftoverKeychainSession() throws {
        #expect(try run() == .nothingToImport)
        #expect(auth.contents.isEmpty && !FileManager.default.fileExists(atPath: directory.path))
        #expect(try run() == .alreadyCompleted)
    }

    @Test func unreadableStoresThrowAndStayPending() throws {
        try writeRN(["note-cal-storage": RNStoreFixture.v9])
        let before = try files()
        #expect(throws: MMKVImportError.missingEncryptionKey) { try run(keychain: MemoryStorage()) }
        let wrongKey = MemoryStorage([MMKVImporter.encryptionKeyID: "fedcba9876543210"])
        #expect(throws: MMKVImportError.unreadableStore) { try run(keychain: wrongKey) }
        #expect(try files() == before && auth.contents.isEmpty)
        #expect(try run() == .imported(skipped: 0))
    }

    @Test func unparsableStoreThrows() throws {
        try writeRN(["note-cal-storage": "{\"state\":"])
        #expect(throws: MMKVImportError.unreadableStore) { try run() }
        #expect(!defaults.bool(forKey: MMKVImporter.completedKey))
    }
}

private struct MemoryStorage: AuthLocalStorage, RNKeychainReading {
    private let values: OSAllocatedUnfairLock<[String: Data]>
    var contents: [String: Data] { values.withLock { $0 } }

    init(_ strings: [String: String] = [:]) { values = .init(initialState: strings.mapValues { Data($0.utf8) }) }

    func store(key: String, value: Data) { values.withLock { $0[key] = value } }
    func retrieve(key: String) throws -> Data? { contents[key] }
    func remove(key: String) { values.withLock { $0[key] = nil } }
    func value(forKey key: String) throws -> Data? { contents[key] }
}
