import Foundation
import NoteCalCore
import os
import SwiftData

/// Pushes saved local records to Supabase. Save the model context before calling `markDirty` or `pushDelete`.
public actor SyncPusher {
    public static let goalsID = "current"
    static let debounce = Duration.milliseconds(2000)
    static let batchSize = 50
    private static let logger = Logger(subsystem: "NoteCal", category: "sync")

    private struct Key: Hashable { var table: SyncTable, id: String }

    private let container: ModelContainer
    private let remote: any SyncRemote
    private let defaults: UserDefaults
    private let sleep: @Sendable (Duration) async throws -> Void
    private var userID: String?
    private var tasks: [Key: Task<Void, Never>] = [:]
    /// Edit counters, so a flush does not clear an item that changed while its request was in flight.
    private var revisions: [Key: Int] = [:]

    public init(container: ModelContainer, remote: any SyncRemote, defaults: sending UserDefaults = .standard,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        (self.container, self.remote, self.defaults, self.sleep) = (container, remote, defaults, sleep)
    }

    /// Signing out (nil) forgets unsent changes and pull progress, so nothing is pushed under the next user.
    public func setUser(_ id: String?) throws {
        if id != userID {
            tasks.values.forEach { $0.cancel() }
            tasks = [:]
        }
        userID = id
        if id == nil { try updateState { ($0.dirty, $0.deleted, $0.lastPull, $0.cursors) = (DirtySet(), DirtySet(), nil, [:]) } }
    }

    /// Cancels every debounced push and waits for running ones. The items stay dirty.
    public func cancelPending() async {
        let pending = tasks.values
        tasks = [:]
        pending.forEach { $0.cancel() }
        for task in pending { await task.value }
    }

    /// Records the edit right away, so it survives a kill, then pushes it after the debounce.
    public func markDirty(table: SyncTable, id: String) throws {
        guard let userID else { return }
        let key = Key(table: table, id: id)
        revisions[key, default: 0] += 1
        let superseded = tasks[key]
        superseded?.cancel()
        tasks[key] = Task {
            await debouncedPush(key, userID: userID)
            // Its request may still be running, and `cancelPending` only knows the newest task.
            await superseded?.value
        }
        try updateState {
            $0.dirty.insert([id], in: table)
            $0.deleted[table].removeAll { $0 == id }
        }
    }

    /// Records the delete right away, then sets `deleted_at` remotely. `flushDirty` retries failures.
    public func pushDelete(table: SyncTable, id: String) async throws {
        guard let userID else { return }
        let key = Key(table: table, id: id)
        revisions[key, default: 0] += 1
        tasks[key]?.cancel()
        try updateState {
            $0.dirty[table].removeAll { $0 == id }
            $0.deleted.insert([id], in: table)
        }
        try await sendDelete(table: table, id: id, userID: userID)
    }

    private func sendDelete(table: SyncTable, id: String, userID: String) async throws {
        let match = switch table {
        case .userGoals: ["user_id": userID]
        case .documents: ["user_id": userID, "date": id]
        default: ["id": id]
        }
        do {
            try await remote.setDeletedAt(.now, in: table, match: match)
        } catch {
            Self.logger.warning("Delete failed for \(table.rawValue): \(error.localizedDescription)")
            return
        }
        guard self.userID == userID else { return }
        try updateState { $0.deleted[table].removeAll { $0 == id } }
    }

    /// Does not verify the auth session; the caller must.
    public func flushDirty() async throws {
        guard let userID else { return }
        let state = try SyncState.load(from: defaults)
        let dirty = state.dirty
        for table in SyncTable.allCases {
            for id in state.deleted[table] {
                try await sendDelete(table: table, id: id, userID: userID)
                guard self.userID == userID else { return }
            }
            for start in stride(from: 0, to: dirty[table].count, by: Self.batchSize) {
                let batch = Array(dirty[table][start...].prefix(Self.batchSize))
                let before = revisions
                let failed = await push(table, batch, userID: userID)
                guard self.userID == userID else { return }
                let done = Set(batch).subtracting(failed).filter {
                    let key = Key(table: table, id: $0)
                    return revisions[key] == before[key]
                }
                try updateState { $0.dirty[table].removeAll(where: done.contains) }
            }
        }
    }

    /// For the first sync. Pending entries are left out; they are marked when they resolve.
    public func markAllLocalDirty(exceptWeights held: Set<String> = []) throws {
        let context = ModelContext(container)
        func ids<Record: PersistentModel>(_ id: (Record) -> String) throws -> [String] {
            try context.fetch(FetchDescriptor<Record>()).map(id)
        }
        let entries = try context.fetch(FetchDescriptor<FoodEntryRecord>()).filter { $0.status != .pending }.map(\.id)
        let local: [SyncTable: [String]] = try [
            .foodEntries: entries,
            .documents: ids { (record: DocumentRecord) in record.date },
            .savedEntries: ids { (record: SavedEntryRecord) in record.id },
            .customMeals: ids { (record: CustomMealRecord) in record.id },
            .weightEntries: ids { (record: WeightEntryRecord) in record.id }.filter { !held.contains($0) },
            .userGoals: ids { (_: GoalsRecord) in Self.goalsID },
        ]
        try updateState { state in local.forEach { state.dirty.insert($1, in: $0) } }
    }

    /// The only safe way to change `SyncState` while the pusher is alive; a separate load and save could lose its writes.
    func updateState(_ change: (inout SyncState) -> Void) throws {
        var state = try SyncState.load(from: defaults)
        change(&state)
        try state.save(to: defaults)
    }

    private func debouncedPush(_ key: Key, userID: String) async {
        do {
            try await sleep(Self.debounce)
            try Task.checkCancellation()
        } catch { return }
        let failed = await push(key.table, [key.id], userID: userID)
        // Cancelled means a newer edit, a delete or a sign-out now owns this item.
        guard !Task.isCancelled else { return }
        tasks[key] = nil
        do {
            try updateState {
                if failed.isEmpty { $0.dirty[key.table].removeAll { $0 == key.id } } else { $0.dirty.insert(failed, in: key.table) }
            }
        } catch {
            Self.logger.error("Could not save sync state: \(error.localizedDescription)")
        }
    }

    /// Returns the ids that failed. Missing and pending items count as done, as in RN.
    private func push(_ table: SyncTable, _ ids: [String], userID: String) async -> [String] {
        do {
            try await upsert(table, ids, userID: userID)
            return []
        } catch {
            Self.logger.warning("Push failed for \(ids.count) \(table.rawValue): \(error.localizedDescription)")
            guard ids.count > 1, !(error is URLError) else { return ids }
            // One row the server rejects must not block the rest of its batch.
            var failed: [String] = []
            for id in ids { failed += await push(table, [id], userID: userID) }
            return failed
        }
    }

    private func upsert(_ table: SyncTable, _ ids: [String], userID: String) async throws {
        let context = ModelContext(container)
        func fetch<Record: PersistentModel>(_ predicate: Predicate<Record>) throws -> [Record] {
            try context.fetch(FetchDescriptor(predicate: predicate))
        }
        switch table {
        case .foodEntries:
            let entries = try fetch(#Predicate<FoodEntryRecord> { ids.contains($0.id) }).map(\.value)
            try await send(entries.filter { $0.status != .pending }.map { try FoodEntryRow($0, userID: userID) }, to: table)
        case .documents:
            try await send(fetch(#Predicate<DocumentRecord> { ids.contains($0.date) }).map { DocumentRow($0.value, userID: userID) }, to: table)
        case .savedEntries:
            try await send(fetch(#Predicate<SavedEntryRecord> { ids.contains($0.id) }).map { try SavedEntryRow($0.value, userID: userID) }, to: table)
        case .customMeals:
            try await send(fetch(#Predicate<CustomMealRecord> { ids.contains($0.id) }).map { try CustomMealRow($0.value, userID: userID) }, to: table)
        case .weightEntries:
            try await send(fetch(#Predicate<WeightEntryRecord> { ids.contains($0.id) }).map { try WeightEntryRow($0.value, userID: userID) }, to: table)
        case .userGoals:
            let units = try AppSettings.load(from: defaults).preferredUnits
            let goals = try context.fetch(FetchDescriptor<GoalsRecord>()).map(\.value)
            try await send(goals.map { try UserGoalsRow($0, preferredUnits: units, userID: userID) }, to: table)
        }
    }

    private func send<Row: Encodable & Sendable>(_ rows: [Row], to table: SyncTable) async throws {
        guard !rows.isEmpty else { return }
        try await remote.upsert(rows, into: table, onConflict: table.onConflict)
    }
}
