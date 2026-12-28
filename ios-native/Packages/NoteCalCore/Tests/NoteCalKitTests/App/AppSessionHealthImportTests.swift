import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@MainActor @Suite(.stopsSessions) struct AppSessionHealthImportTests {
    private let fixture: AppSessionFixture

    init() async { fixture = await AppSessionFixture() }

    private func sample(_ uuid: String, externalUUID: String? = nil) -> HealthWeightSample {
        HealthWeightSample(uuid: uuid, externalUUID: externalUUID, weightKg: 71, date: healthDate)
    }

    private func weights(_ session: AppSession) throws -> [WeightEntry] {
        try ModelContext(#require(session.container)).fetch(FetchDescriptor<WeightEntryRecord>(sortBy: [SortDescriptor(\.id)])).map(\.value)
    }

    private func pushedWeightIDs() async -> [String] {
        await fixture.remote.upserts.filter { $0.table == .weightEntries }.flatMap(\.rows).compactMap { $0["id"] }
    }

    @Test func importWaitsForTheFirstSuccessfulPull() async throws {
        let edited = WeightEntry(id: "health-H", date: "20260115", weightKg: 80, note: "note", photoUris: ["u/w/1.jpg"], createdAt: healthDate)
        let own = WeightEntry(id: "own", date: "20260115", weightKg: 79, createdAt: healthDate)
        _ = try fixture.stores.open(userA)
        try fixture.enableHealth(for: userA)
        await fixture.health.setSamples([sample("H"), sample("ECHO", externalUUID: "own")])
        await fixture.remote.serve([try WeightEntryRow(edited, userID: userA), try WeightEntryRow(own, userID: userA)], from: .weightEntries)
        await fixture.remote.failFetch(of: .weightEntries)

        let session = try await fixture.launch(as: userA)
        await session.foregrounded()
        fixture.health.notifyWeightChange()
        for _ in 0..<100 { await Task.yield() }
        #expect(await fixture.health.reads.isEmpty)
        #expect(try weights(session).isEmpty)
        #expect(try fixture.state(userA).dirty.weight_entries.isEmpty)
        #expect(await pushedWeightIDs().isEmpty)

        await fixture.remote.failFetch(of: nil)
        await fixture.health.setSamples([sample("H"), sample("ECHO", externalUUID: "own"), sample("NEW")])
        await session.foregrounded()
        #expect(try weights(session).map(\.id) == ["health-H", "health-NEW", "own"])
        #expect(try weights(session).first == edited)
        #expect(try !fixture.state(userA).dirty.weight_entries.contains("health-H"))
        #expect(await !pushedWeightIDs().contains("health-H"))
    }

    @Test func healthChangesStillExportBeforeTheFirstPull() async throws {
        _ = try fixture.stores.open(userA)
        try fixture.enableHealth(for: userA)
        await fixture.remote.failFetch(of: .weightEntries)
        let session = try await fixture.launch(as: userA)
        try fixture.saveWeight("w", photos: [], in: #require(session.container))
        try await session.services?.health.markWeightChanged(id: "w")
        await session.foregrounded()
        #expect(await fixture.health.log == ["save w"])
        #expect(await fixture.health.reads.isEmpty)
    }

    @Test func signedOutImportNeedsNoPull() async throws {
        let session = try await fixture.launch()
        let services = try #require(session.services)
        var settings = HealthSettings()
        settings.healthEnabled = true
        try settings.save(to: services.defaults)
        await fixture.health.setSamples([sample("A")])
        await services.startHealthSync()
        #expect(try weights(session).map(\.id) == ["health-A"])

        await fixture.health.setSamples([sample("A"), sample("B")])
        fixture.health.notifyWeightChange()
        try await eventually { try weights(session).map(\.id) == ["health-A", "health-B"] }
    }
}
