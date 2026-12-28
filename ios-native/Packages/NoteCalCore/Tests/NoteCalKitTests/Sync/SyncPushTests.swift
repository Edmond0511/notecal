import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let date = Date(timeIntervalSince1970: 1_768_465_800)
private let macros = Macros(kcal: 1, protein: 1, fat: 1, carbs: 1)

private func entry(_ id: String, _ status: EntryStatus = .ok, text: String = "egg") -> Entry {
    Entry(id: id, date: "20260115", rawText: text, status: status, items: [], createdAt: date, updatedAt: date)
}

actor FakeRemote: SyncRemote {
    struct Rejected: Error {}
    struct Upsert { var table: SyncTable, onConflict: String, rows: [[String: String]] }

    var upserts: [Upsert] = []
    var tombstones: [SyncTable: [String: String]] = [:]
    var failure: (any Error)?
    var rejectedID: String?
    var onUpsert: (@Sendable () async throws -> Void)?
    var changed: [SyncTable: [any Sendable]] = [:]
    var fetches: [SyncTable: Date?] = [:]
    var latest: Date?
    var failedFetch: SyncTable?
    var onFetch: (@Sendable () async throws -> Void)?
    var session: Result<String, any Error> = .success("U")

    func fail(with error: (any Error)?) { failure = error }
    func reject(id: String) { rejectedID = id }
    func duringUpsert(_ body: @escaping @Sendable () async throws -> Void) { onUpsert = body }
    func serve(_ rows: [any Sendable], from table: SyncTable) { changed[table] = rows }
    func setLatest(_ date: Date?) { latest = date }
    func failFetch(of table: SyncTable?) { failedFetch = table }
    func duringFetch(_ body: @escaping @Sendable () async throws -> Void) { onFetch = body }
    func setSession(_ result: Result<String, any Error>) { session = result }

    func upsert<Row: Encodable & Sendable>(_ rows: [Row], into table: SyncTable, onConflict: String) async throws {
        let json = try JSONSerialization.jsonObject(with: NoteCalJSON.encoder.encode(rows)) as? [[String: Any]] ?? []
        let strings = json.map { $0.compactMapValues { $0 as? String } }
        upserts.append(Upsert(table: table, onConflict: onConflict, rows: strings))
        try await onUpsert?()
        if let failure { throw failure }
        if strings.contains(where: { $0["id"] == rejectedID && rejectedID != nil }) { throw Rejected() }
    }

    func setDeletedAt(_: Date, in table: SyncTable, match: [String: String]) async throws {
        tombstones[table] = match
        if let failure { throw failure }
    }

    func fetchChanged<Row: Decodable & Sendable>(_: Row.Type, table: SyncTable, since: Date?, userID _: String) async throws -> ChangedRows<Row> {
        fetches[table] = .some(since)
        try await onFetch?()
        if table == failedFetch { throw Rejected() }
        return ChangedRows(rows: try (changed[table] ?? []).map { try #require($0 as? Row) }, latest: latest)
    }

    func fetchGoals(userID: String) async throws -> UserGoalsRow? {
        try await fetchChanged(UserGoalsRow.self, table: .userGoals, since: nil, userID: userID).rows.first
    }

    func sessionUserID() async throws -> String { try session.get() }
}

/// Holds every debounce until the test releases it.
private actor Clock {
    private(set) var requested: [Duration] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func sleep(_ duration: Duration) async {
        requested.append(duration)
        await withCheckedContinuation { waiting.append($0) }
    }

    func release(after count: Int) async {
        while requested.count < count { await Task.yield() }
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

@Suite final class SyncPushTests {
    private let suite = "SyncPushTests-\(UUID().uuidString)"
    private let container: ModelContainer
    private let remote = FakeRemote()
    private let clock = Clock()
    private let pusher: SyncPusher

    init() async throws {
        container = try NoteCalStore.makeContainer(inMemory: true)
        pusher = SyncPusher(container: container, remote: remote, defaults: try #require(UserDefaults(suiteName: suite)),
                            sleep: { [clock] in await clock.sleep($0) })
        try await pusher.setUser("u")
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    private func save(_ records: any PersistentModel...) throws {
        let context = ModelContext(container)
        records.forEach { context.insert($0) }
        try context.save()
    }

    private func saveOneOfEach() throws {
        let input = UserGoalsInput(sex: .male, age: 30, heightCm: 180, weightKg: 80, activityLevel: .light, goalType: .maintain)
        try save(
            FoodEntryRecord(entry("e")), FoodEntryRecord(entry("p", .pending)),
            DocumentRecord(Document(date: "20260115", content: "egg", lastModified: date)),
            SavedEntryRecord(SavedEntry(id: "s", rawText: "egg", items: [], totalKcal: 1, createdAt: date, lastUsedAt: date, usageCount: 1)),
            CustomMealRecord(CustomMeal(id: "m", name: "M", items: [], totalMacros: macros, createdAt: date, updatedAt: date, lastUsedAt: date, usageCount: 1)),
            WeightEntryRecord(WeightEntry(id: "w", date: "20260115", weightKg: 80, createdAt: date)),
            GoalsRecord(UserGoals(input: input, bmr: 1, tdee: 1, targetKcal: 1, targetProtein: 1, targetFat: 1, targetCarbs: 1, createdAt: date, updatedAt: date)))
    }

    private func dirty() throws -> DirtySet { try SyncState.load(from: #require(UserDefaults(suiteName: suite))).dirty }

    private func deleted() throws -> DirtySet { try SyncState.load(from: #require(UserDefaults(suiteName: suite))).deleted }

    private func waitUntil(_ condition: () async throws -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while try await !condition() {
            try #require(ContinuousClock.now < deadline, "timed out")
            await Task.yield()
        }
    }

    @Test func debounceCoalescesEditsPerItem() async throws {
        try save(FoodEntryRecord(entry("1")), FoodEntryRecord(entry("2")))
        for id in ["1", "1", "1", "2"] { try await pusher.markDirty(table: .foodEntries, id: id) }
        #expect(try dirty()[.foodEntries] == ["1", "2"])
        #expect(await remote.upserts.isEmpty)
        await clock.release(after: 4)
        try await waitUntil { try dirty() == DirtySet() }
        #expect(await remote.upserts.compactMap { $0.rows.first?["id"] }.sorted() == ["1", "2"])
        #expect(await clock.requested.allSatisfy { $0 == .seconds(2) })
    }

    @Test func failedPushIsDirtyAgain() async throws {
        try save(FoodEntryRecord(entry("1")))
        await remote.fail(with: URLError(.notConnectedToInternet))
        try await pusher.markDirty(table: .foodEntries, id: "1")
        // Cleared here so only the failure path can put it back.
        try await pusher.updateState { $0.dirty = DirtySet() }
        await clock.release(after: 1)
        try await waitUntil { try dirty()[.foodEntries] == ["1"] }
        #expect(await remote.upserts.count == 1)
    }

    @Test func firstSyncPushesEveryTableWithItsConflictTarget() async throws {
        try saveOneOfEach()
        try await pusher.markAllLocalDirty()
        try await pusher.markAllLocalDirty()
        let marked = try dirty()
        #expect(SyncTable.allCases.map { marked[$0] } == [["e"], ["20260115"], ["s"], ["m"], ["w"], ["current"]])
        try await pusher.flushDirty()
        let upserts = await remote.upserts
        #expect(upserts.map(\.table) == SyncTable.allCases)
        #expect(upserts.map(\.onConflict) == ["id", "user_id,date", "id", "id", "id", "user_id"])
        #expect(upserts.allSatisfy { $0.rows.count == 1 && $0.rows[0]["user_id"] == "u" })
        #expect(try dirty() == DirtySet())
    }

    @Test func pendingAndMissingEntriesAreSkipped() async throws {
        try save(FoodEntryRecord(entry("p", .pending)))
        try await pusher.updateState { $0.dirty.food_entries = ["p", "gone"] }
        try await pusher.flushDirty()
        #expect(await remote.upserts.isEmpty)
        #expect(try dirty() == DirtySet())
    }

    @Test func flushSendsBatchesOf50AndKeepsOnlyRejectedRows() async throws {
        let ids = (0..<120).map(String.init)
        try ids.forEach { try save(FoodEntryRecord(entry($0))) }
        try await pusher.markAllLocalDirty()
        try await pusher.flushDirty()
        #expect(await remote.upserts.map(\.rows.count) == [50, 50, 20])

        await remote.reject(id: "7")
        try await pusher.updateState { $0.dirty.food_entries = ["6", "7", "8"] }
        try await pusher.flushDirty()
        #expect(try dirty()[.foodEntries] == ["7"])
    }

    @Test func offlineFlushKeepsTheBatchWithoutRetryingEachRow() async throws {
        try save(FoodEntryRecord(entry("1")), FoodEntryRecord(entry("2")))
        try await pusher.updateState { $0.dirty.food_entries = ["1", "2"] }
        await remote.fail(with: URLError(.notConnectedToInternet))
        try await pusher.flushDirty()
        #expect(await remote.upserts.count == 1)
        #expect(try dirty()[.foodEntries] == ["1", "2"])
    }

    @Test func editDuringFlushStaysDirty() async throws {
        try save(FoodEntryRecord(entry("1")))
        try await pusher.updateState { $0.dirty.food_entries = ["1"] }
        await remote.duringUpsert { [pusher] in try await pusher.markDirty(table: .foodEntries, id: "1") }
        try await pusher.flushDirty()
        #expect(try dirty()[.foodEntries] == ["1"])
        await clock.release(after: 1)
    }

    @Test(arguments: [
        (.userGoals, "current", ["user_id": "u"]),
        (.documents, "20260115", ["user_id": "u", "date": "20260115"]),
        (.foodEntries, "1", ["id": "1"]), (.savedEntries, "1", ["id": "1"]),
        (.customMeals, "1", ["id": "1"]), (.weightEntries, "1", ["id": "1"]),
    ] as [(SyncTable, String, [String: String])])
    func deleteTombstonesTheRowAndRetriesFailures(table: SyncTable, id: String, match: [String: String]) async throws {
        await remote.fail(with: FakeRemote.Rejected())
        try await pusher.markDirty(table: table, id: id)
        try await pusher.pushDelete(table: table, id: id)
        #expect(await remote.tombstones == [table: match])
        #expect(try dirty() == DirtySet() && deleted()[table] == [id])

        await remote.fail(with: nil)
        try await pusher.flushDirty()
        #expect(await remote.upserts.isEmpty)
        #expect(try deleted() == DirtySet())
        await clock.release(after: 1)
    }

    @Test func itemAddedBackIsNoLongerDeleted() async throws {
        await remote.fail(with: URLError(.notConnectedToInternet))
        try await pusher.pushDelete(table: .documents, id: "20260115")
        try await pusher.markDirty(table: .documents, id: "20260115")
        #expect(try deleted() == DirtySet() && dirty()[.documents] == ["20260115"])
        await clock.release(after: 1)
    }

    @Test func signOutCancelsPushesAndClearsSyncState() async throws {
        try save(FoodEntryRecord(entry("1")))
        try await pusher.markDirty(table: .foodEntries, id: "1")
        try await pusher.updateState { ($0.lastPull, $0.cursors, $0.deleted.documents) = (date, ["documents": date], ["20260115"]) }
        try await pusher.setUser(nil)
        await clock.release(after: 1)
        try await pusher.markDirty(table: .foodEntries, id: "1")
        try await pusher.flushDirty()
        #expect(await remote.upserts.isEmpty)
        #expect(try SyncState.load(from: #require(UserDefaults(suiteName: suite))) == SyncState())
    }
}
