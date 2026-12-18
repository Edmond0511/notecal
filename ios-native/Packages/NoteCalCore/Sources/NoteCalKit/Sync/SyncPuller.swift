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

    private let container: ModelContainer
    private let remote: any SyncRemote
    private let pusher: SyncPusher
    private let defaults: UserDefaults

    init(container: ModelContainer, remote: any SyncRemote, pusher: SyncPusher, defaults: sending UserDefaults) {
        (self.container, self.remote, self.pusher, self.defaults) = (container, remote, pusher, defaults)
    }

    func hasPulled() throws -> Bool { try SyncState.load(from: defaults).lastPull != nil }

    /// A table that fails to download does not block the others, but keeps `lastPull` so its changes are fetched again.
    func pull(userID: String) async throws {
        let since = try SyncState.load(from: defaults).lastPull
        let started = Date.now
        let remote = remote
        async let entries = download(.foodEntries) { try await remote.fetchChanged(FoodEntryRow.self, table: $0, since: since, userID: userID) }
        async let documents = download(.documents) { try await remote.fetchChanged(DocumentRow.self, table: $0, since: since, userID: userID) }
        async let saved = download(.savedEntries) { try await remote.fetchChanged(SavedEntryRow.self, table: $0, since: since, userID: userID) }
        async let meals = download(.customMeals) { try await remote.fetchChanged(CustomMealRow.self, table: $0, since: since, userID: userID) }
        async let weights = download(.weightEntries) { try await remote.fetchChanged(WeightEntryRow.self, table: $0, since: since, userID: userID) }
        async let goals = download(.userGoals) { _ in try await remote.fetchGoals(userID: userID) }

        let applied = try await [
            merge(entries, into: FoodEntryRecord.self, .foodEntries),
            merge(documents, into: DocumentRecord.self, .documents),
            merge(saved, into: SavedEntryRecord.self, .savedEntries),
            merge(meals, into: CustomMealRecord.self, .customMeals),
            merge(weights, into: WeightEntryRecord.self, .weightEntries),
            mergeGoals(goals, since: since),
        ]
        guard applied.allSatisfy({ $0 }) else { return }
        try Task.checkCancellation()
        try await pusher.updateState { $0.lastPull = started }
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
        _ download: Result<[Record.Row], any Error>, into _: Record.Type, _ table: SyncTable
    ) throws -> Bool {
        guard case .success(let rows) = download else { return false }
        try Task.checkCancellation()
        guard !rows.isEmpty else { return true }
        let context = ModelContext(container)
        let dirty = Set(try SyncState.load(from: defaults).dirty[table])
        var local = Dictionary(try context.fetch(FetchDescriptor<Record>()).map { ($0.syncID, $0) }, uniquingKeysWith: { $1 })
        for row in rows {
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
        let isDirty = try SyncState.load(from: defaults).dirty[.userGoals].contains(SyncPusher.goalsID)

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
