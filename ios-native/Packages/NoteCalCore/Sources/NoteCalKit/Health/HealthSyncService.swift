import Foundation
import NoteCalCore
import os
import SwiftData

/// Mirrors saved local records to Apple Health. Save the model context before calling a `mark` method.
/// Marks made while Health is off are ignored, as in RN.
public actor HealthSyncService {
    static let debounce = Duration.milliseconds(1500)
    static let maxFailures = 5
    private static let logger = Logger(subsystem: "NoteCal", category: "health")

    private struct Key: Hashable { var table: HealthTable, id: String }
    private struct Attempt { var key: Key, queue: WritableKeyPath<HealthDirtyState, HealthDirtySet>, revision: Int?, isDenied = false }

    private let container: ModelContainer
    private let client: HealthClient
    private let defaults: UserDefaults
    private let store: HealthDirtyStore
    private let sleep: @Sendable (Duration) async throws -> Void
    private var debounceTask: Task<Void, Never>?
    private var lastFlush: Task<Void, any Error>?
    private var observer: Task<Void, Never>?
    private var isStopped = false
    /// Edit counters, so a flush does not clear an item that changed while it was being written.
    private var revisions: [Key: Int] = [:]

    public init(container: ModelContainer, client: HealthClient, defaults: sending UserDefaults = .standard,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        (self.container, self.client, self.defaults, self.sleep) = (container, client, defaults, sleep)
        store = HealthDirtyStore(defaults: defaults)
    }

    public func markEntryChanged(id: String) throws { try mark(.food_entries, id, in: \.writes) }
    public func markEntryDeleted(id: String) throws { try mark(.food_entries, id, in: \.deletes) }
    public func markWeightChanged(id: String) throws { try mark(.weight_entries, id, in: \.writes) }
    public func markWeightDeleted(id: String) throws { try mark(.weight_entries, id, in: \.deletes) }

    /// For when the user disconnects Apple Health.
    public func clearDirty() throws {
        debounceTask?.cancel()
        try store.update { $0 = HealthDirtyState() }
    }

    /// Final. Lets the current write finish, so an entry is never half saved. Later marks are stored but not written.
    public func stop() async {
        isStopped = true
        debounceTask?.cancel()
        observer?.cancel()
        await debounceTask?.value
        _ = await lastFlush?.result
        await observer?.value
    }

    /// Flushes run one at a time: two overlapping delete-then-write passes could duplicate samples.
    public func flush() async throws {
        let previous = lastFlush
        let task = Task {
            _ = await previous?.result
            try await pushAll()
        }
        lastFlush = task
        try await task.value
    }

    public func fullHealthSync() async throws {
        try await flush()
        try await pullWeights()
    }

    /// Adds weights other apps wrote to Apple Health.
    public func pullWeights() async throws {
        let settings = try HealthSettings.load(from: defaults)
        guard settings.healthEnabled, settings.weightSyncEnabled else { return }
        // Taken before the read, so a sample added during it is still found next time.
        let now = Date.now
        let samples: [HealthWeightSample]
        do {
            samples = try await client.readWeight(since: settings.lastHealthPull ?? now.addingTimeInterval(-30 * 24 * 60 * 60))
        } catch HealthError.notAuthorized {
            return try updateSettings { $0.healthAuthRevoked = true }
        }
        guard !isStopped else { return }
        let context = ModelContext(container)
        let local = try context.fetch(FetchDescriptor<WeightEntryRecord>())
        let ids = Set(local.map(\.id)), sampleIDs = Set(local.compactMap(\.healthSampleId))
        var origins = try AdoptedHealthWeights.origins(in: defaults)
        for sample in samples where !sampleIDs.contains(sample.uuid) && !ids.contains("health-\(sample.uuid)")
            && !(sample.externalUUID.map(ids.contains) ?? false) {
            context.insert(WeightEntryRecord(WeightEntry(id: "health-\(sample.uuid)", date: Self.dayKey(sample.date), weightKg: sample.weightKg,
                                                         createdAt: sample.date, source: .health, healthSampleId: sample.uuid)))
            origins["health-\(sample.uuid)"] = sample.externalUUID.map {
                .init(externalID: $0, weightKg: sample.weightKg, date: Self.dayKey(sample.date))
            }
        }
        defaults.set(try NoteCalJSON.encoder.encode(origins), forKey: AdoptedHealthWeights.originsKey)
        try context.save()
        try updateSettings { $0.lastHealthPull = now }
    }

    /// Pulls on every Health weight change until `stopWeightObserver`.
    public func startWeightObserver() {
        guard observer == nil else { return }
        observer = Task {
            for await _ in client.weightChanges() {
                do { try await pullWeights() } catch { Self.logger.error("Health weight pull failed: \(error.localizedDescription)") }
            }
        }
    }

    public func stopWeightObserver() {
        observer?.cancel()
        observer = nil
    }

    private static func dayKey(_ date: Date) -> DayKey { DayKeys.key(for: date) }

    private func mark(_ table: HealthTable, _ id: String, in queue: WritableKeyPath<HealthDirtyState, HealthDirtySet>) throws {
        guard try HealthSettings.load(from: defaults).healthEnabled else { return }
        revisions[Key(table: table, id: id), default: 0] += 1
        try store.update { state in
            // Only the latest intent counts; a write already deletes the old samples first.
            state.writes[table].removeAll { $0 == id }
            state.deletes[table].removeAll { $0 == id }
            state[keyPath: queue][table].append(id)
        }
        guard !isStopped else { return }
        debounceTask?.cancel()
        debounceTask = Task {
            do {
                try await sleep(Self.debounce)
                try Task.checkCancellation()
            } catch { return }
            do { try await flush() } catch { Self.logger.error("Health flush failed: \(error.localizedDescription)") }
        }
    }

    private func pushAll() async throws {
        let settings = try HealthSettings.load(from: defaults)
        guard settings.healthEnabled else { return }
        var attempts: [Attempt] = []
        if settings.pushNutritionEnabled { attempts += try await push(.food_entries) }
        if settings.weightSyncEnabled { attempts += try await push(.weight_entries) }
        // Items denied by a full revoke are not counted, so they sync once access is restored.
        if !attempts.isEmpty, attempts.allSatisfy(\.isDenied), client.isSharingDenied {
            return try updateSettings { $0.healthAuthRevoked = true }
        }
        for attempt in attempts where attempt.isDenied { try settle(attempt, failed: true) }
    }

    /// The caller must settle the denied attempts.
    private func push(_ table: HealthTable) async throws -> [Attempt] {
        var attempts: [Attempt] = []
        for id in try store.load().deletes[table] where try !isStopped && store.load().deletes[table].contains(id) {
            attempts.append(try await attempt(table, id, in: \.deletes) {
                switch table {
                case .food_entries: try await client.deleteFoodEntry(id: id)
                case .weight_entries: try await client.deleteWeight(id: id)
                }
            })
        }
        for id in try store.load().writes[table] where try !isStopped && store.load().writes[table].contains(id) {
            switch table {
            case .food_entries:
                guard let entry = try fetch(#Predicate<FoodEntryRecord> { $0.id == id })?.value else { try drop(table, id); continue }
                guard entry.status == .ok else { continue }
                attempts.append(try await attempt(table, id, in: \.writes) { try await client.writeFoodEntry(entry) })
            case .weight_entries:
                guard let weight = try fetch(#Predicate<WeightEntryRecord> { $0.id == id })?.value, weight.source != .health else {
                    try drop(table, id)
                    continue
                }
                attempts.append(try await attempt(table, id, in: \.writes) { try await client.writeWeight(weight) })
            }
        }
        return attempts
    }

    private func attempt(_ table: HealthTable, _ id: String, in queue: WritableKeyPath<HealthDirtyState, HealthDirtySet>,
                         _ body: () async throws -> Void) async throws -> Attempt {
        let key = Key(table: table, id: id)
        var attempt = Attempt(key: key, queue: queue, revision: revisions[key])
        do {
            try await body()
            try settle(attempt, failed: false)
        } catch {
            Self.logger.warning("Health push failed for \(table.rawValue): \(error.localizedDescription)")
            attempt.isDenied = error as? HealthError == .notAuthorized
            if !attempt.isDenied { try settle(attempt, failed: true) }
        }
        return attempt
    }

    private func settle(_ attempt: Attempt, failed: Bool) throws {
        let (table, id) = (attempt.key.table, attempt.key.id)
        guard revisions[attempt.key] == attempt.revision else { return }
        try store.update { state in
            guard state[keyPath: attempt.queue][table].contains(id) else { return }
            let count = state.failures[id, default: 0] + 1
            let isDone = !failed || count >= Self.maxFailures
            state.failures[id] = isDone ? nil : count
            if isDone { state[keyPath: attempt.queue][table].removeAll { $0 == id } }
        }
    }

    private func drop(_ table: HealthTable, _ id: String) throws {
        try store.update { state in
            state.writes[table].removeAll { $0 == id }
            state.failures[id] = nil
        }
    }

    private func fetch<Record: PersistentModel>(_ predicate: Predicate<Record>) throws -> Record? {
        try ModelContext(container).fetch(FetchDescriptor(predicate: predicate)).first
    }

    private func updateSettings(_ change: (inout HealthSettings) -> Void) throws {
        var settings = try HealthSettings.load(from: defaults)
        change(&settings)
        try settings.save(to: defaults)
    }
}
