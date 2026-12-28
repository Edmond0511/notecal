import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@Suite final class HealthSyncPullTests {
    private let fixture: HealthSyncFixture
    private var service: HealthSyncService { fixture.service }
    private var store: FakeHealthSyncStore { fixture.store }

    init() throws { fixture = try HealthSyncFixture() }

    private func sample(_ uuid: String, externalUUID: String? = nil, date: Date = healthDate) -> HealthWeightSample {
        HealthWeightSample(uuid: uuid, externalUUID: externalUUID, weightKg: 71, date: date)
    }

    private func weights() throws -> [WeightEntry] {
        try ModelContext(fixture.container).fetch(FetchDescriptor<WeightEntryRecord>(sortBy: [SortDescriptor(\.id)])).map(\.value)
    }

    @Test func importsOnlyUnknownSamples() async throws {
        try fixture.save(healthWeight("mine"), healthWeight("renamed", source: .health, sampleID: "KNOWN"))
        // Local time, so a UTC day key would be wrong in most time zones.
        let late = try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 23, minute: 59)))
        let early = try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 6, hour: 0, minute: 1)))
        await store.setSamples([sample("ECHO", externalUUID: "mine"), sample("KNOWN"), sample("A", date: late),
                                sample("B", externalUUID: "other-app", date: early)])
        try await service.pullWeights()
        try await service.pullWeights()
        let imported = try weights().filter { $0.id.hasPrefix("health-") }
        #expect(imported == [
            WeightEntry(id: "health-A", date: "20260105", weightKg: 71, createdAt: late, source: .health, healthSampleId: "A"),
            WeightEntry(id: "health-B", date: "20260106", weightKg: 71, createdAt: early, source: .health, healthSampleId: "B"),
        ])
        #expect(try weights().count == 4)
    }

    @Test func weightRestoredWithoutItsHealthLinkIsNotImportedAgain() async throws {
        let edited = WeightEntry(id: "health-A", date: "20260115", weightKg: 80, note: "note", photoUris: ["u/w/1.jpg"], createdAt: healthDate)
        try fixture.save(WeightEntryRecord(WeightEntryRow(edited, userID: "u").value()))
        await store.setSamples([sample("A")])
        try await service.pullWeights()
        #expect(try weights() == [edited])
    }

    @Test func readsThirtyDaysBackThenSinceLastPull() async throws {
        let start = Date.now
        try await service.pullWeights()
        let lastPull = try #require(try fixture.settings().lastHealthPull)
        #expect(abs(lastPull.timeIntervalSince(start)) < 5)
        try await service.pullWeights()
        let reads = await store.reads
        #expect(abs(reads[0].timeIntervalSince(start) + 30 * 24 * 60 * 60) < 5)
        #expect(reads[1] == lastPull)
    }

    @Test func failedReadKeepsLastPull() async throws {
        await store.failReads(.failed("locked"))
        await #expect(throws: HealthError.failed("locked")) { try await service.pullWeights() }
        #expect(try !fixture.settings().healthAuthRevoked)
        await store.failReads(.notAuthorized)
        try await service.pullWeights()
        #expect(try fixture.settings().healthAuthRevoked && fixture.settings().lastHealthPull == nil)
    }

    @Test func togglesStopThePull() async throws {
        try fixture.updateSettings { $0.weightSyncEnabled = false }
        try await service.pullWeights()
        try fixture.updateSettings { ($0.healthEnabled, $0.weightSyncEnabled) = (false, true) }
        try await service.pullWeights()
        #expect(await store.reads.isEmpty)
    }

    @Test func weightChangesTriggerAPull() async throws {
        await store.setSamples([sample("A")])
        await service.startWeightObserver()
        store.notifyWeightChange()
        let deadline = ContinuousClock.now + .seconds(10)
        while try weights().isEmpty {
            try #require(ContinuousClock.now < deadline, "timed out")
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(try weights().map(\.id) == ["health-A"])
        await service.stopWeightObserver()
    }

    @Test func fullSyncPushesThenPulls() async throws {
        try fixture.save(healthEntry("e"), healthWeight("w"))
        try await service.markWeightChanged(id: "w")
        try await service.markEntryChanged(id: "e")
        await store.setSamples([sample("ECHO", externalUUID: "w"), sample("A")])
        try await service.fullHealthSync()
        #expect(await store.log == ["save e", "save w"])
        #expect(try weights().map(\.id) == ["health-A", "w"])
    }
}
