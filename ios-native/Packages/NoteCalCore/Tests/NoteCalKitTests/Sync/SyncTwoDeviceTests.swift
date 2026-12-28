import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let morning = Date.now - 6 * 3600
private let day = "20260115"

private func entry(_ id: String, _ text: String) -> Entry {
    Entry(id: id, date: day, rawText: text, status: .ok, items: [], createdAt: morning, updatedAt: morning)
}

private func note(_ text: String, at date: Date) -> DocumentRecord {
    DocumentRecord(Document(date: day, content: text, lastModified: date))
}

private func makeDefaults(_ suite: String) throws -> sending UserDefaults { try #require(UserDefaults(suiteName: suite)) }

/// Keeps rows like Postgres does, with the triggers from the migrations.
private actor FakeServer: SyncRemote {
    private var tables: [SyncTable: [String: [String: Any]]] = [:]
    private var isOffline = false
    private var clockOffset: TimeInterval = 0
    private(set) var upsertCount = 0

    func setOffline(_ value: Bool) { isOffline = value }
    func setClockOffset(_ value: TimeInterval) { clockOffset = value }
    func liveIDs(in table: SyncTable) -> [String] {
        (tables[table] ?? [:]).filter { $0.value["deleted_at"] is NSNull? }.keys.sorted()
    }

    func upsert<Row: Encodable & Sendable>(_ rows: [Row], into table: SyncTable, onConflict: String) async throws {
        try checkOnline()
        upsertCount += 1
        let json = try JSONSerialization.jsonObject(with: NoteCalJSON.encoder.encode(rows)) as? [[String: Any]] ?? []
        for row in json {
            let key = try #require(row[Self.key(table)] as? String)
            write(row, to: table, key: key)
        }
    }

    func setDeletedAt(_ date: Date, in table: SyncTable, match: [String: String]) async throws {
        try checkOnline()
        let key = try #require(match[Self.key(table)])
        guard var row = tables[table]?[key] else { return }
        row["deleted_at"] = Self.text(date)
        write(row, to: table, key: key)
    }

    func fetchChanged<Row: Decodable & Sendable>(_: Row.Type, table: SyncTable, since: Date?, userID _: String) async throws -> ChangedRows<Row> {
        try checkOnline()
        let changed = (tables[table] ?? [:]).values.filter { row in
            since.map { row["synced_at"] as? String ?? "" > Self.text($0) } ?? true
        }
        let rows = try NoteCalJSON.decoder.decode([Row].self, from: JSONSerialization.data(withJSONObject: Array(changed)))
        let latest = changed.compactMap { $0["synced_at"] as? String }.max()
        return ChangedRows(rows: rows, latest: try latest.map { try Date($0, strategy: Self.style) })
    }

    func fetchGoals(userID _: String) async throws -> UserGoalsRow? {
        try checkOnline()
        return nil
    }

    func sessionUserID() async throws -> String { "u" }

    private func write(_ row: [String: Any], to table: SyncTable, key: String) {
        var row = row
        let hasUpdatedAtTrigger = [.foodEntries, .customMeals, .weightEntries].contains(table)
        if tables[table]?[key] != nil, hasUpdatedAtTrigger { row["updated_at"] = Self.text(.now + clockOffset) }
        row["synced_at"] = Self.text(.now + clockOffset)
        tables[table, default: [:]][key] = row
    }

    private func checkOnline() throws { if isOffline { throw URLError(.notConnectedToInternet) } }
    private static func key(_ table: SyncTable) -> String { table == .documents ? "date" : "id" }
    private static let style = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static func text(_ date: Date) -> String { date.formatted(style) }
}

@MainActor private final class Device {
    let container: ModelContainer
    let service: SyncService
    private let suite = "SyncTwoDeviceTests-\(UUID().uuidString)"

    init(_ server: FakeServer) async throws {
        container = try NoteCalStore.makeContainer(inMemory: true)
        // Debounced pushes never fire, so only `fullSync` pushes.
        let pusher = SyncPusher(container: container, remote: server, defaults: try makeDefaults(suite),
                                sleep: { _ in try await Task.sleep(for: .seconds(3600)) })
        service = SyncService(container: container, remote: server, pusher: pusher, defaults: try makeDefaults(suite))
        try await service.setUser("u")
        await service.fullSync()
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    func save(_ record: any PersistentModel, _ table: SyncTable, _ id: String) async throws {
        let context = ModelContext(container)
        context.insert(record)
        try context.save()
        try await service.pusher.markDirty(table: table, id: id)
    }

    func edit<Record: PersistentModel>(_: Record.Type, _ table: SyncTable, _ id: String, _ change: (Record) -> Void) async throws {
        let context = ModelContext(container)
        change(try #require(try context.fetch(FetchDescriptor<Record>()).first))
        try context.save()
        try await service.pusher.markDirty(table: table, id: id)
    }

    func delete<Record: PersistentModel>(_: Record.Type, _ table: SyncTable, _ id: String) async throws {
        let context = ModelContext(container)
        try context.delete(model: Record.self)
        try context.save()
        try await service.pusher.pushDelete(table: table, id: id)
    }

    func all<Record: PersistentModel, Value>(_ value: (Record) -> Value) throws -> [Value] {
        try ModelContext(container).fetch(FetchDescriptor<Record>()).map(value)
    }

    func entries() throws -> [String] { try all { (record: FoodEntryRecord) in record.rawText } }
    func notes() throws -> [String] { try all { (record: DocumentRecord) in record.content } }
}

@MainActor @Suite struct SyncTwoDeviceTests {
    private let server = FakeServer()

    @Test func deletedSavedEntryReachesTheOtherDevice() async throws {
        let phone = try await Device(server)
        let saved = SavedEntry(id: "s", rawText: "egg", items: [], totalKcal: 1, createdAt: morning, lastUsedAt: morning, usageCount: 1)
        try await phone.save(SavedEntryRecord(saved), .savedEntries, "s")
        await phone.service.fullSync()
        let other = try await Device(server)
        #expect(try other.all { (record: SavedEntryRecord) in record.id } == ["s"])

        try await phone.delete(SavedEntryRecord.self, .savedEntries, "s")
        await other.service.fullSync()
        #expect(try other.all { (record: SavedEntryRecord) in record.id } == [])
    }

    @Test func entryAddedOfflineReachesADeviceThatSyncedFirst() async throws {
        let (phone, other) = (try await Device(server), try await Device(server))
        try await phone.save(FoodEntryRecord(entry("1", "egg")), .foodEntries, "1")
        await other.service.fullSync()
        await phone.service.fullSync()
        await other.service.fullSync()
        #expect(try other.entries() == ["egg"])
    }

    @Test func lateNoteEditReachesADeviceThatSyncedFirst() async throws {
        let phone = try await Device(server)
        try await phone.save(note("- egg", at: morning), .documents, day)
        await phone.service.fullSync()
        let other = try await Device(server)
        #expect(try other.notes() == ["- egg"])

        try await phone.edit(DocumentRecord.self, .documents, day) {
            $0.update(from: Document(date: day, content: "- egg\n- toast", lastModified: morning + 60))
        }
        await other.service.fullSync()
        await phone.service.fullSync()
        await other.service.fullSync()
        #expect(try other.notes() == ["- egg\n- toast"])
    }

    @Test func offlineDeleteIsSentOnceOnline() async throws {
        let phone = try await Device(server)
        try await phone.save(FoodEntryRecord(entry("1", "egg")), .foodEntries, "1")
        await phone.service.fullSync()
        let other = try await Device(server)

        await server.setOffline(true)
        try await phone.delete(FoodEntryRecord.self, .foodEntries, "1")
        await phone.service.fullSync()
        await server.setOffline(false)
        await phone.service.fullSync()
        await other.service.fullSync()
        #expect(await server.liveIDs(in: .foodEntries) == [])
        #expect(try phone.entries() == [] && other.entries() == [])
    }

    /// The same gap covers a phone clock that runs fast and a write that commits after a pull began.
    @Test func editStampedBeforeTheOtherDevicesClockIsNotMissed() async throws {
        await server.setClockOffset(-10)
        let phone = try await Device(server)
        try await phone.save(FoodEntryRecord(entry("1", "egg")), .foodEntries, "1")
        await phone.service.fullSync()
        let other = try await Device(server)

        try await phone.edit(FoodEntryRecord.self, .foodEntries, "1") { $0.rawText = "2 eggs" }
        await phone.service.fullSync()
        await other.service.fullSync()
        #expect(try other.entries() == ["2 eggs"])
    }

    @Test func pulledRowsAreNotPushedBack() async throws {
        let phone = try await Device(server)
        try await phone.save(FoodEntryRecord(entry("1", "egg")), .foodEntries, "1")
        await phone.service.fullSync()
        let other = try await Device(server)
        for _ in 0..<5 {
            await phone.service.fullSync()
            await other.service.fullSync()
        }
        #expect(await server.upsertCount == 1)
    }
}
