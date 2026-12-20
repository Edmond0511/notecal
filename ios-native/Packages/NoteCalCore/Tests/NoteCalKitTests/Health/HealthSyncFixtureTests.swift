import Foundation
import NoteCalCore
import os
import SwiftData
import Testing
@testable import NoteCalKit

let healthDate = Date(timeIntervalSince1970: 1_768_465_800)

func healthEntry(_ id: String, _ status: EntryStatus = .ok, water: Double? = nil) -> FoodEntryRecord {
    let item = FoodItem(id: "i", entryId: id, label: "egg", qty: 1, unit: "g", source: .fdc, sourceId: "1",
                        macros: Macros(kcal: 10, protein: 0, fat: 0, carbs: 0, water: water), confidence: 1)
    return FoodEntryRecord(Entry(id: id, date: "20260115", rawText: "egg", status: status, items: [item], createdAt: healthDate, updatedAt: healthDate))
}

func healthWeight(_ id: String, source: WeightEntry.Source? = nil, sampleID: String? = nil) -> WeightEntryRecord {
    WeightEntryRecord(WeightEntry(id: id, date: "20260115", weightKg: 80, createdAt: healthDate, source: source, healthSampleId: sampleID))
}

/// Default for the fakes of other suites.
extension HealthStore {
    var isSharingDenied: Bool { false }
}

actor FakeHealthSyncStore: HealthStore {
    nonisolated let isAvailable = true
    private let sharingDenied = OSAllocatedUnfairLock(initialState: false)
    nonisolated var isSharingDenied: Bool { sharingDenied.withLock { $0 } }
    private(set) var log: [String] = []
    private(set) var deleted: [String] = []
    private var failure: @Sendable (HealthQuantity, _ isSave: Bool) -> HealthError? = { _, _ in nil }
    private var samples: [HealthWeightSample] = []
    private var readFailure: HealthError?
    private(set) var reads: [Date] = []
    private let changes = AsyncStream.makeStream(of: Void.self)
    private var onSave: (@Sendable () async -> Void)?

    func fail(_ failure: @escaping @Sendable (HealthQuantity, Bool) -> HealthError?) { self.failure = failure }
    nonisolated func setSharingDenied(_ isDenied: Bool) { sharingDenied.withLock { $0 = isDenied } }
    func failReads(_ error: HealthError?) { readFailure = error }
    func setSamples(_ samples: [HealthWeightSample]) { self.samples = samples }
    nonisolated func notifyWeightChange() { changes.continuation.yield() }
    func duringNextSave(_ body: @escaping @Sendable () async -> Void) { onSave = body }

    func requestAuthorization(write: [HealthQuantity], read: [HealthQuantity]) {}

    func save(_ sample: HealthSample) async throws {
        let body = onSave
        onSave = nil
        await body?()
        if let error = failure(sample.quantity, true) { throw error }
        log.append("save \(sample.externalID)")
    }

    func delete(_ quantity: HealthQuantity, externalID: String) throws {
        deleted.append(externalID)
        if let error = failure(quantity, false) { throw error }
    }

    func weightSamples(since: Date) throws -> [HealthWeightSample] {
        reads.append(since)
        if let readFailure { throw readFailure }
        return samples
    }

    nonisolated func weightChanges() -> AsyncStream<Void> { changes.stream }
}

/// Holds every debounce until the test releases it.
actor HealthSyncClock {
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

final class HealthSyncFixture {
    private let suite = "HealthSyncTests-\(UUID().uuidString)"
    let container: ModelContainer
    let store = FakeHealthSyncStore()
    let clock = HealthSyncClock()
    let service: HealthSyncService

    init() throws {
        container = try NoteCalStore.makeContainer(inMemory: true)
        service = HealthSyncService(container: container, client: HealthClient(store: store), defaults: try #require(UserDefaults(suiteName: suite)),
                                    sleep: { [clock] in await clock.sleep($0) })
        try updateSettings { $0.healthEnabled = true }
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    func defaults() throws -> UserDefaults { try #require(UserDefaults(suiteName: suite)) }
    func state() throws -> HealthDirtyState { try HealthDirtyStore(defaults: defaults()).load() }
    func settings() throws -> HealthSettings { try HealthSettings.load(from: defaults()) }

    func updateSettings(_ change: (inout HealthSettings) -> Void) throws {
        var settings = try settings()
        change(&settings)
        try settings.save(to: defaults())
    }

    func save(_ records: any PersistentModel...) throws {
        let context = ModelContext(container)
        records.forEach { context.insert($0) }
        try context.save()
    }
}
