import Foundation
import NoteCalCore
import os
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

    private func importSignedOut(_ samples: [HealthWeightSample]) async throws {
        let container = try fixture.stores.open(nil)
        let defaults = fixture.stores.defaults(for: nil)
        var settings = HealthSettings()
        settings.healthEnabled = true
        try settings.save(to: defaults)
        await fixture.health.setSamples(samples)
        try await HealthSyncService(container: container, client: HealthClient(store: fixture.health),
                                    defaults: fixture.stores.defaults(for: nil)).pullWeights()
    }

    private func editSignedOut(_ id: String, _ change: (WeightEntryRecord) -> Void) throws {
        let context = ModelContext(try fixture.stores.open(nil))
        change(try #require(try context.fetch(FetchDescriptor<WeightEntryRecord>(predicate: #Predicate { $0.id == id })).first))
        try context.save()
    }

    private let edited = WeightEntry(id: "health-H", date: "20260115", weightKg: 80, note: "note", photoUris: ["u/w/1.jpg"], createdAt: healthDate)
    private let own = WeightEntry(id: "own", date: "20260115", weightKg: 79, createdAt: healthDate)

    private func serveWeights() async throws {
        await fixture.remote.serve([try WeightEntryRow(edited, userID: userA), try WeightEntryRow(own, userID: userA)], from: .weightEntries)
    }

    private func expectServerWeights(_ session: AppSession) throws {
        let weights = try weights(session)
        #expect(weights.map(\.id) == ["health-H", "own"])
        #expect(weights.first?.weightKg == 80 && weights.first?.note == "note" && weights.first?.photoUris == ["u/w/1.jpg"])
    }

    @Test func signedOutImportNeverReplacesServerWeights() async throws {
        try await importSignedOut([sample("H"), sample("ECHO", externalUUID: "own")])
        try await serveWeights()
        let session = try await fixture.launch(as: userA)
        await session.foregrounded()
        try expectServerWeights(session)
        #expect(await pushedWeightIDs().isEmpty)
    }

    @Test(arguments: [SyncTable.weightEntries, .documents]) func failedFirstPullKeepsServerWeights(table: SyncTable) async throws {
        try await importSignedOut([sample("H"), sample("ECHO", externalUUID: "own"), sample("NEW")])
        let photo = try fixture.photoStore.save(jpeg: Data([1]))
        try editSignedOut("health-H") { $0.photoUris = [photo] }
        try editSignedOut("health-NEW") { ($0.note, $0.photoUris) = ("mine", [photo]) }
        try await serveWeights()
        await fixture.remote.failFetch(of: table)

        let session = try await fixture.launch(as: userA)
        await session.foregrounded()
        #expect(try weights(session).map(\.id).contains("health-NEW"))
        #expect(try fixture.state(userA).dirty.weight_entries.isEmpty)
        #expect(await Set(pushedWeightIDs()).isSubset(of: ["own"]), "a retried first sync pushes pulled rows back unchanged")

        await fixture.remote.failFetch(of: nil)
        await session.foregrounded()
        #expect(try weights(session).map(\.id) == ["health-H", "health-NEW", "own"])
        #expect(try weights(session).first?.weightKg == 80 && weights(session).first?.photoUris == ["u/w/1.jpg"])
        #expect(try weights(session)[1].note == "mine")
        #expect(await Set(pushedWeightIDs()).subtracting(["own"]) == ["health-NEW"])
    }

    @Test func offlineFirstSyncFinishesOnReconnect() async throws {
        try await importSignedOut([sample("H"), sample("ECHO", externalUUID: "own"), sample("NEW")])
        let typed = try fixture.stores.open(nil)
        try fixture.saveWeight("typed", photos: [], in: typed)
        try await serveWeights()
        await fixture.remote.fail(with: URLError(.notConnectedToInternet))
        await fixture.remote.duringFetch { throw URLError(.notConnectedToInternet) }
        let session = try await fixture.launch(as: userA)
        await session.foregrounded()
        #expect(try weights(session).map(\.id) == ["health-ECHO", "health-H", "health-NEW", "typed"])
        #expect(try fixture.state(userA).dirty.weight_entries == ["typed"])

        await fixture.remote.fail(with: nil)
        await fixture.remote.duringFetch {}
        await session.foregrounded()
        #expect(try weights(session).map(\.id) == ["health-H", "health-NEW", "own", "typed"])
        #expect(try weights(session).first?.weightKg == 80)
        #expect(await !pushedWeightIDs().contains("health-H"))
        #expect(await pushedWeightIDs().contains("health-NEW"))
    }

    @Test func signedOutImportAndEditsReachANewAccount() async throws {
        let old = HealthWeightSample(uuid: "OLD", externalUUID: "other-app", weightKg: 71, date: .now.addingTimeInterval(-90 * 24 * 60 * 60))
        try await importSignedOut([old])
        try editSignedOut("health-OLD") { ($0.weightKg, $0.note) = (72, "mine") }
        let session = try await fixture.launch(as: userA)
        await session.foregrounded()
        #expect(try weights(session).map(\.weightKg) == [72])
        let rows = await fixture.remote.upserts.filter { $0.table == .weightEntries }.flatMap(\.rows)
        #expect(rows.map { $0["id"] } == ["health-OLD"] && rows.map { $0["note"] } == ["mine"])
        #expect(try fixture.state(userA).dirty.weight_entries.isEmpty)
    }

    private enum Edit: CaseIterable { case note, photo, weight, date }

    @Test(arguments: Edit.allCases) private func copyEditedWhileSignedOutIsKept(edit: Edit) async throws {
        try await importSignedOut([sample("ECHO", externalUUID: "own")])
        let photo = try fixture.photoStore.save(jpeg: Data([1]))
        try editSignedOut("health-ECHO") {
            switch edit {
            case .note: $0.note = "mine"
            case .photo: $0.photoUris = [photo]
            case .weight: $0.weightKg = 72
            case .date: $0.date = "20260101"
            }
        }
        try await serveWeights()
        let session = try await fixture.launch(as: userA)
        await session.foregrounded()
        #expect(try weights(session).map(\.id) == ["health-ECHO", "health-H", "own"])
        #expect(await pushedWeightIDs().contains("health-ECHO"))
    }

    @Test func heldWeightsAreNeverSavedAsDirtyByTheFirstPush() async throws {
        try await importSignedOut([sample("H")])
        try fixture.saveWeight("typed", photos: [], in: fixture.stores.open(nil))
        try await serveWeights()
        await fixture.remote.failFetch(of: .weightEntries)
        let suite = fixture.temporary.suite(userA)
        let saved = OSAllocatedUnfairLock(initialState: Set<String>())
        let observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            guard let defaults = UserDefaults(suiteName: suite), let state = try? SyncState.load(from: defaults) else { return }
            saved.withLock { $0.formUnion(state.dirty.weight_entries) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let session = try await fixture.launch(as: userA)
        await session.foregrounded()
        #expect(saved.withLock { $0 } == ["typed"])
    }

    @Test func weightEditedAfterSignInIsPushedAsUsual() async throws {
        try await importSignedOut([sample("H")])
        await fixture.remote.failFetch(of: .weightEntries)
        await fixture.photos.fail(with: URLError(.notConnectedToInternet))
        let session = try await fixture.launch(as: userA)
        await session.foregrounded()
        let store = try #require(WeightStore(session: session, photoStore: fixture.photoStore))
        try await store.update(#require(weights(session).first), date: "20260115", weightKg: 72, newPhotos: [Data([1])])
        await session.foregrounded()
        #expect(await pushedWeightIDs().contains("health-H"))
        #expect(try fixture.state(userA).dirty.weight_entries.isEmpty)

        await fixture.photos.fail(with: nil)
        await session.services?.photos.flush()
        #expect(try weights(session).first?.photoUris?.first?.hasPrefix(userA) == true)
        #expect(try fixture.state(userA).dirty.weight_entries == ["health-H"], "the uploaded path still has to be pushed")
    }
}
