import Foundation
import NoteCalCore
import os
import SwiftData

protocol SyncedRow: Decodable, Sendable {
    associatedtype Value
    var syncID: String { get }
    var deletedAt: Date? { get }
    func value() throws -> Value
}

protocol SyncedRecord: PersistentModel {
    associatedtype Row: SyncedRow
    var syncID: String { get }
    init(_ value: Row.Value)
    func update(from value: Row.Value)
    func isOlder(than row: Row) -> Bool
    func keepingLocalFields(in value: Row.Value) -> Row.Value
}

extension SyncedRecord {
    func keepingLocalFields(in value: Row.Value) -> Row.Value { value }
}

/// Applies remote changes to the local store.
actor SyncPuller {
    private static let logger = Logger(subsystem: "NoteCal", category: "sync")
    /// Longer than a write can take, so one that commits after a newer row was pulled is still seen next time.
    static let overlap: TimeInterval = 30

    private let container: ModelContainer
    private let remote: any SyncRemote
    private let pusher: SyncPusher
    private let defaults: UserDefaults

    init(container: ModelContainer, remote: any SyncRemote, pusher: SyncPusher, defaults: sending UserDefaults) {
        (self.container, self.remote, self.pusher, self.defaults) = (container, remote, pusher, defaults)
    }

    func hasPulled() throws -> Bool { try SyncState.load(from: defaults).lastPull != nil }

    /// A table that fails to download does not block the others. It keeps its cursor, so its changes are fetched again.
    func pull(userID: String) async throws {
        let state = try SyncState.load(from: defaults)
        let started = Date.now
        let remote = remote
        let since = state.cursors.mapValues { $0 - Self.overlap }
        async let entries = download(.foodEntries) { try await remote.fetchChanged(FoodEntryRow.self, table: $0, since: since[$0.rawValue], userID: userID) }
        async let documents = download(.documents) { try await remote.fetchChanged(DocumentRow.self, table: $0, since: since[$0.rawValue], userID: userID) }
        async let saved = download(.savedEntries) { try await remote.fetchChanged(SavedEntryRow.self, table: $0, since: since[$0.rawValue], userID: userID) }
        async let meals = download(.customMeals) { try await remote.fetchChanged(CustomMealRow.self, table: $0, since: since[$0.rawValue], userID: userID) }
        async let weights = download(.weightEntries) { try await remote.fetchChanged(WeightEntryRow.self, table: $0, since: since[$0.rawValue], userID: userID) }
        async let goals = download(.userGoals) { _ in try await remote.fetchGoals(userID: userID) }

        let applied = try await [
            merge(entries, into: FoodEntryRecord.self, .foodEntries),
            merge(documents, into: DocumentRecord.self, .documents),
            merge(saved, into: SavedEntryRecord.self, .savedEntries),
            merge(meals, into: CustomMealRecord.self, .customMeals),
            merge(weights, into: WeightEntryRecord.self, .weightEntries),
            mergeGoals(goals, since: state.lastPull),
        ]
        let latest = await [
            SyncTable.foodEntries: entries.latest(), .documents: documents.latest(), .savedEntries: saved.latest(),
            .customMeals: meals.latest(), .weightEntries: weights.latest(),
        ].compactMapValues { $0 }
        try Task.checkCancellation()
        try await pusher.updateState { state in
            for (table, date) in latest { state.cursors[table.rawValue] = date }
            if applied.allSatisfy({ $0 }) { state.lastPull = started }
        }
    }

    private nonisolated func download<Output: Sendable>(
        _ table: SyncTable, _ fetch: @Sendable (SyncTable) async throws -> Output
    ) async -> Result<Output, any Error> {
        do {
            return .success(try await fetch(table))
        } catch {
            Self.logger.error("Pull failed for \(table.rawValue): \(error.localizedDescription)")
            return .failure(error)
        }
    }

    /// Returns false when the download failed.
    private func merge<Record: SyncedRecord>(
        _ download: Result<ChangedRows<Record.Row>, any Error>, into _: Record.Type, _ table: SyncTable
    ) throws -> Bool {
        guard case .success(let changed) = download else { return false }
        try Task.checkCancellation()
        guard !changed.rows.isEmpty else { return true }
        let context = ModelContext(container)
        let state = try SyncState.load(from: defaults)
        let (dirty, deleted) = (Set(state.dirty[table]), Set(state.deleted[table]))
        var local = Dictionary(try context.fetch(FetchDescriptor<Record>()).map { ($0.syncID, $0) }, uniquingKeysWith: { $1 })
        for row in changed.rows where !deleted.contains(row.syncID) {
            let record = local[row.syncID]
            if row.deletedAt != nil {
                // Remote deletes win even over unsynced local edits.
                if let record { context.delete(record) }
                local[row.syncID] = nil
                continue
            }
            if let record, dirty.contains(row.syncID) || !record.isOlder(than: row) { continue }
            do {
                let value = try row.value()
                if let record {
                    record.update(from: record.keepingLocalFields(in: value))
                } else {
                    let new = Record(value)
                    context.insert(new)
                    local[row.syncID] = new
                }
            } catch {
                Self.logger.error("Skipped \(table.rawValue) row \(row.syncID): \(String(describing: error))")
            }
        }
        try context.save()
        return true
    }

    private func mergeGoals(_ download: Result<UserGoalsRow?, any Error>, since: Date?) throws -> Bool {
        guard case .success(let row) = download else { return false }
        try Task.checkCancellation()
        let context = ModelContext(container)
        let record = try context.fetch(FetchDescriptor<GoalsRecord>()).first
        let state = try SyncState.load(from: defaults)
        guard !state.deleted[.userGoals].contains(SyncPusher.goalsID) else { return true }
        let isDirty = state.dirty[.userGoals].contains(SyncPusher.goalsID)

        guard let row, row.deletedAt == nil else {
            // Before the first sync, a missing row only means the local goals were never pushed.
            let clearsLocal = row != nil || (since != nil && !isDirty)
            if clearsLocal, let record {
                context.delete(record)
                try context.save()
            }
            return true
        }
        if isDirty { return true }
        if let record, row.updatedAt <= record.updatedAt { return true }
        let goals: UserGoals, units: UnitSystem
        do {
            (goals, units) = (try row.value(), try row.unitSystem())
        } catch {
            Self.logger.error("Skipped user_goals row: \(String(describing: error))")
            return true
        }
        var settings = try AppSettings.load(from: defaults)
        if let record { record.update(from: goals) } else { context.insert(GoalsRecord(goals)) }
        try context.save()
        if settings.preferredUnits != units {
            settings.preferredUnits = units
            try settings.save(to: defaults)
        }
        return true
    }
}

extension Result {
    fileprivate func latest<Row>() -> Date? where Success == ChangedRows<Row> { try? get().latest }
}

extension FoodEntryRow: SyncedRow { var syncID: String { id } }
extension DocumentRow: SyncedRow { var syncID: String { date } }
extension SavedEntryRow: SyncedRow { var syncID: String { id } }
extension CustomMealRow: SyncedRow { var syncID: String { id } }
extension WeightEntryRow: SyncedRow { var syncID: String { id } }

extension FoodEntryRecord: SyncedRecord {
    var syncID: String { id }
    func isOlder(than row: FoodEntryRow) -> Bool { updatedAt < row.updatedAt }
    func keepingLocalFields(in value: Entry) -> Entry {
        var value = value
        value.errorReason = errorReason
        return value
    }
}

extension DocumentRecord: SyncedRecord {
    var syncID: String { date }
    func isOlder(than row: DocumentRow) -> Bool {
        lastModified < row.lastModified || (content.isEmpty && !row.content.isEmpty)
    }
}

extension SavedEntryRecord: SyncedRecord {
    var syncID: String { id }
    func isOlder(than row: SavedEntryRow) -> Bool { lastUsedAt < row.lastUsedAt }
}

extension CustomMealRecord: SyncedRecord {
    var syncID: String { id }
    func isOlder(than row: CustomMealRow) -> Bool { updatedAt < row.updatedAt }
}

extension WeightEntryRecord: SyncedRecord {
    var syncID: String { id }
    /// Weights have no local `updatedAt`.
    func isOlder(than row: WeightEntryRow) -> Bool { createdAt < row.updatedAt }
    func keepingLocalFields(in value: WeightEntry) -> WeightEntry {
        var value = value
        (value.source, value.healthSampleId) = (source, healthSampleId)
        return value
    }
}
