import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let old = Date(timeIntervalSince1970: 1_768_465_800)
private let new = old + 60
private let macros = Macros(kcal: 1, protein: 1, fat: 1, carbs: 1)
private let day = "20260115"

private func entry(_ id: String, _ text: String, at date: Date = old, error: Entry.ErrorReason? = nil) -> Entry {
    Entry(id: id, date: day, rawText: text, status: .ok, errorReason: error, items: [], createdAt: old, updatedAt: date)
}
private func document(_ text: String, at date: Date = old) -> Document { Document(date: day, content: text, lastModified: date) }
private func saved(_ text: String, at date: Date = old) -> SavedEntry {
    SavedEntry(id: "1", rawText: text, items: [], totalKcal: 1, createdAt: old, lastUsedAt: date, usageCount: 1)
}
private func meal(_ name: String, at date: Date = old) -> CustomMeal {
    CustomMeal(id: "1", name: name, items: [], totalMacros: macros, createdAt: old, updatedAt: date, lastUsedAt: old, usageCount: 1)
}
private func weight(_ note: String) -> WeightEntry {
    WeightEntry(id: "1", date: day, weightKg: 80, note: note, createdAt: old, source: .health, healthSampleId: "h")
}
private func goals(kcal: Double, at date: Date = old) -> UserGoals {
    let input = UserGoalsInput(sex: .male, age: 30, heightCm: 180, weightKg: 80, activityLevel: .light, goalType: .maintain)
    return UserGoals(input: input, bmr: 1, tdee: 1, targetKcal: kcal, targetProtein: 1, targetFat: 1, targetCarbs: 1, createdAt: old, updatedAt: date)
}

@Suite final class SyncPullTests {
    private let suite = "SyncPullTests-\(UUID().uuidString)"
    private let container: ModelContainer
    private let remote = FakeRemote()
    private let pusher: SyncPusher
    private let puller: SyncPuller

    init() async throws {
        container = try NoteCalStore.makeContainer(inMemory: true)
        pusher = SyncPusher(container: container, remote: remote, defaults: try #require(UserDefaults(suiteName: suite)))
        puller = SyncPuller(container: container, remote: remote, pusher: pusher, defaults: try #require(UserDefaults(suiteName: suite)))
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    private func save(_ records: any PersistentModel...) throws {
        let context = ModelContext(container)
        records.forEach { context.insert($0) }
        try context.save()
    }

    private func all<Record: PersistentModel, Value>(_ value: (Record) -> Value) throws -> [Value] {
        try ModelContext(container).fetch(FetchDescriptor<Record>()).map(value)
    }

    /// The text field of every synced record, by table.
    private func texts() throws -> [SyncTable: [String]] {
        try [
            .foodEntries: all { (record: FoodEntryRecord) in record.rawText },
            .documents: all { (record: DocumentRecord) in record.content },
            .savedEntries: all { (record: SavedEntryRecord) in record.rawText },
            .customMeals: all { (record: CustomMealRecord) in record.name },
            .weightEntries: all { (record: WeightEntryRecord) in record.note ?? "" },
        ]
    }

    private func everyTable(_ text: String) -> [SyncTable: [String]] {
        [.foodEntries: [text], .documents: [text], .savedEntries: [text], .customMeals: [text], .weightEntries: [text]]
    }

    private func saveLocal() throws {
        try save(FoodEntryRecord(entry("1", "local")), DocumentRecord(document("local")), SavedEntryRecord(saved("local")),
                 CustomMealRecord(meal("local")), WeightEntryRecord(weight("local")))
    }

    private func serveRemote(at date: Date, deleted: Date? = nil) async throws {
        var (food, doc) = (try FoodEntryRow(entry("1", "remote", at: date), userID: "u"), DocumentRow(document("remote", at: date), userID: "u"))
        var (save, custom) = (try SavedEntryRow(saved("remote", at: date), userID: "u"), try CustomMealRow(meal("remote", at: date), userID: "u"))
        var kg = try WeightEntryRow(weight("remote"), userID: "u", now: date)
        (food.deletedAt, doc.deletedAt, save.deletedAt, custom.deletedAt, kg.deletedAt) = (deleted, deleted, deleted, deleted, deleted)
        await remote.serve([food], from: .foodEntries)
        await remote.serve([doc], from: .documents)
        await remote.serve([save], from: .savedEntries)
        await remote.serve([custom], from: .customMeals)
        await remote.serve([kg], from: .weightEntries)
    }

    private func markAllDirty() async throws {
        try await pusher.updateState { state in
            for table in SyncTable.allCases { state.dirty[table] = ["1", day, SyncPusher.goalsID] }
        }
    }

    private func state() throws -> SyncState { try SyncState.load(from: #require(UserDefaults(suiteName: suite))) }

    @Test func newRemoteRowsAreInserted() async throws {
        try await serveRemote(at: old)
        try await puller.pull(userID: "u")
        #expect(try texts() == everyTable("remote"))
    }

    @Test(arguments: [(old - 1, "local"), (old, "local"), (new, "remote")])
    func newerSideWins(remoteDate: Date, winner: String) async throws {
        try saveLocal()
        try await serveRemote(at: remoteDate)
        try await puller.pull(userID: "u")
        #expect(try texts() == everyTable(winner))
    }

    @Test func dirtyLocalBeatsNewerRemote() async throws {
        try saveLocal()
        try await markAllDirty()
        try await serveRemote(at: new)
        try await puller.pull(userID: "u")
        #expect(try texts() == everyTable("local"))
    }

    @Test func tombstoneRemovesEvenDirtyLocal() async throws {
        try saveLocal()
        try await markAllDirty()
        try await serveRemote(at: old - 1, deleted: new)
        try await puller.pull(userID: "u")
        #expect(try texts().values.allSatisfy(\.isEmpty))
    }

    @Test func emptyDocumentTakesOlderRemoteContent() async throws {
        try save(DocumentRecord(document("", at: new)))
        await remote.serve([DocumentRow(document("remote", at: old), userID: "u")], from: .documents)
        try await puller.pull(userID: "u")
        #expect(try texts()[.documents] == ["remote"])
    }

    @Test func localOnlyFieldsSurviveAPulledUpdate() async throws {
        try save(FoodEntryRecord(entry("1", "local", error: .rate_limit)), WeightEntryRecord(weight("local")))
        try await serveRemote(at: new)
        try await puller.pull(userID: "u")
        let entries = try all { (record: FoodEntryRecord) in record.value }
        let weights = try all { (record: WeightEntryRecord) in record.value }
        #expect(entries == [entry("1", "remote", at: new, error: .rate_limit)])
        #expect(weights == [weight("remote")])
    }

    @Test func badRowIsSkippedWithoutStoppingThePull() async throws {
        var bad = try FoodEntryRow(entry("bad", "bad"), userID: "u")
        bad.status = "unheard_of"
        await remote.serve([bad, try FoodEntryRow(entry("2", "good"), userID: "u")], from: .foodEntries)
        try await puller.pull(userID: "u")
        #expect(try texts()[.foodEntries] == ["good"])
        #expect(try state().lastPull != nil)
    }

    @Test func lastPullIsTakenBeforeTheQueriesAndSavedAfter() async throws {
        try await pusher.updateState { $0.lastPull = old }
        let suite = suite
        await remote.duringFetch {
            #expect(try SyncState.load(from: #require(UserDefaults(suiteName: suite))).lastPull == old)
            try await Task.sleep(for: .milliseconds(20))
        }
        let before = Date.now
        try await puller.pull(userID: "u")
        let lastPull = try #require(try state().lastPull)
        #expect(lastPull >= before - 0.002 && lastPull < Date.now - 0.01)
    }

    @Test func eachTableResumesShortlyBeforeTheNewestRowItSaw() async throws {
        await remote.setLatest(new)
        await remote.failFetch(of: .documents)
        try await pusher.updateState { $0.cursors = [SyncTable.documents.rawValue: old] }
        try await puller.pull(userID: "u")
        await remote.setLatest(nil)
        await remote.failFetch(of: nil)
        try await puller.pull(userID: "u")
        let fetches = await remote.fetches
        #expect(fetches.count == 6)
        for (table, since) in fetches {
            #expect(since == (table == .userGoals ? nil : (table == .documents ? old : new) - SyncPuller.overlap), "\(table)")
        }
    }

    @Test func pullDoesNotBringBackAnUnsentDelete() async throws {
        try await pusher.updateState { state in
            for table in SyncTable.allCases { state.deleted[table] = ["1", day, SyncPusher.goalsID] }
        }
        try await serveRemote(at: new)
        await remote.serve([try goalsRow(at: new)], from: .userGoals)
        try await puller.pull(userID: "u")
        #expect(try texts().values.allSatisfy(\.isEmpty))
        #expect(try all { (record: GoalsRecord) in record.targetKcal } == [])
    }

    @Test func failedTableKeepsLastPullButAppliesTheOthers() async throws {
        try await pusher.updateState { $0.lastPull = old }
        try await serveRemote(at: new)
        await remote.failFetch(of: .documents)
        try await puller.pull(userID: "u")
        #expect(try texts()[.foodEntries] == ["remote"] && texts()[.documents] == [])
        #expect(try state().lastPull == old)
    }

    // MARK: Goals

    private func pullGoals(local: UserGoals?, remote row: UserGoalsRow?, since: Date? = old, dirty: Bool = false) async throws -> [Double] {
        if let local { try save(GoalsRecord(local)) }
        try await pusher.updateState { state in
            state.lastPull = since
            state.dirty.user_goals = dirty ? [SyncPusher.goalsID] : []
        }
        await remote.serve(row.map { [$0] } ?? [], from: .userGoals)
        try await puller.pull(userID: "u")
        return try all { (record: GoalsRecord) in record.targetKcal }
    }

    private func goalsRow(at date: Date, deleted: Date? = nil) throws -> UserGoalsRow {
        var row = try UserGoalsRow(goals(kcal: 2, at: date), preferredUnits: .imperial, userID: "u")
        row.deletedAt = deleted
        return row
    }

    private func units() throws -> UnitSystem { try AppSettings.load(from: #require(UserDefaults(suiteName: suite))).preferredUnits }

    @Test(arguments: [(nil, false, [1]), (old, true, [1]), (old, false, [])] as [(Date?, Bool, [Double])])
    func missingGoalsRowClearsOnlyCleanGoalsAfterTheFirstSync(since: Date?, dirty: Bool, expected: [Double]) async throws {
        #expect(try await pullGoals(local: goals(kcal: 1), remote: nil, since: since, dirty: dirty) == expected)
    }

    @Test func deletedGoalsRowClearsDirtyGoals() async throws {
        #expect(try await pullGoals(local: goals(kcal: 1), remote: goalsRow(at: old, deleted: new), since: nil, dirty: true) == [])
    }

    @Test(arguments: [(old, false, 1, .metric), (new, true, 1, .metric), (new, false, 2, .imperial)] as [(Date, Bool, Double, UnitSystem)])
    func newerGoalsApplyWithTheirUnitsUnlessDirty(date: Date, dirty: Bool, kcal: Double, unitSystem: UnitSystem) async throws {
        #expect(try await pullGoals(local: goals(kcal: 1), remote: goalsRow(at: date), dirty: dirty) == [kcal])
        #expect(try units() == unitSystem)
    }

    @Test func goalsAreRestoredOnANewDevice() async throws {
        #expect(try await pullGoals(local: nil, remote: goalsRow(at: old), since: nil) == [2])
        #expect(try units() == .imperial)
    }
}
