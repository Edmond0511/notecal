import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@Suite final class HealthSyncPushTests {
    private let fixture: HealthSyncFixture
    private var service: HealthSyncService { fixture.service }
    private var store: FakeHealthSyncStore { fixture.store }

    init() throws { fixture = try HealthSyncFixture() }

    @Test func debounceCoalescesEdits() async throws {
        try fixture.save(healthEntry("1"), healthEntry("2"))
        for id in ["1", "1", "2"] { try await service.markEntryChanged(id: id) }
        #expect(await store.log.isEmpty)
        await fixture.clock.release(after: 3)
        let deadline = ContinuousClock.now + .seconds(10)
        while try fixture.state() != HealthDirtyState() {
            try #require(ContinuousClock.now < deadline, "timed out")
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(await store.log == ["save 1", "save 2"])
        #expect(await fixture.clock.requested == Array(repeating: .milliseconds(1500), count: 3))
    }

    @Test func deletesRunBeforeWrites() async throws {
        try fixture.save(healthEntry("new"))
        try await service.markEntryChanged(id: "new")
        try await service.markEntryDeleted(id: "old")
        try await service.flush()
        #expect(await store.deleted.first == "old")
        #expect(await store.log == ["save new"])
        #expect(try fixture.state() == HealthDirtyState())
    }

    @Test func onlyOkEntriesAreWrittenAndMissingOnesDropped() async throws {
        try fixture.save(healthEntry("p", .pending), healthEntry("x", .error), healthEntry("ok"))
        for id in ["p", "x", "ok", "gone"] { try await service.markEntryChanged(id: id) }
        try await service.flush()
        #expect(await store.log == ["save ok"])
        #expect(try fixture.state().writes.food_entries == ["p", "x"])
    }

    @Test func healthWeightsAreNeverPushed() async throws {
        try fixture.save(healthWeight("mine"), healthWeight("theirs", source: .health))
        for id in ["mine", "theirs"] { try await service.markWeightChanged(id: id) }
        try await service.flush()
        #expect(await store.log == ["save mine"])
        #expect(try fixture.state() == HealthDirtyState())
    }

    @Test func failuresAreDroppedAfterFiveTries() async throws {
        try fixture.save(healthWeight("w"))
        await store.fail { _, _ in .failed("locked") }
        try await service.markWeightChanged(id: "w")
        try await service.markEntryDeleted(id: "e")
        for attempt in 1...4 {
            try await service.flush()
            #expect(try fixture.state().failures == ["w": attempt, "e": attempt])
        }
        #expect(try fixture.state().writes.weight_entries == ["w"] && fixture.state().deletes.food_entries == ["e"])
        try await service.flush()
        #expect(try fixture.state() == HealthDirtyState())
        #expect(try !fixture.settings().healthAuthRevoked)
    }

    @Test func partialDenialDoesNotStallTheQueue() async throws {
        try fixture.save(healthEntry("water", water: 250), healthEntry("egg"))
        await store.fail { quantity, isSave in quantity == .water && isSave ? .notAuthorized : nil }
        for id in ["water", "egg"] { try await service.markEntryChanged(id: id) }
        try await service.flush()
        #expect(await store.log.contains("save egg"))
        #expect(try fixture.state().writes.food_entries == ["water"])
        #expect(try fixture.state().failures == ["water": 1])
        #expect(try !fixture.settings().healthAuthRevoked)
    }

    @Test func revokedAccessKeepsItemsUntilRestored() async throws {
        try fixture.save(healthEntry("1"), healthWeight("w"))
        await store.fail { _, _ in .notAuthorized }
        store.setSharingDenied(true)
        try await service.markEntryChanged(id: "1")
        try await service.markWeightChanged(id: "w")
        try await service.markEntryDeleted(id: "old")
        let queued = try fixture.state()
        for _ in 1...6 { try await service.flush() }
        #expect(try fixture.settings().healthAuthRevoked)
        #expect(try fixture.state() == queued && queued.failures.isEmpty)

        await store.fail { _, _ in nil }
        store.setSharingDenied(false)
        try await service.flush()
        #expect(await store.log == ["save 1", "save w"])
        #expect(try fixture.state() == HealthDirtyState())
    }

    @Test func partlyDeniedEntryAloneIsNotRevoked() async throws {
        try fixture.save(healthEntry("water", water: 250))
        await store.fail { quantity, isSave in quantity == .water && isSave ? .notAuthorized : nil }
        try await service.markEntryChanged(id: "water")
        for attempt in 1...4 {
            try await service.flush()
            #expect(try fixture.state().failures == ["water": attempt])
        }
        try await service.flush()
        #expect(try fixture.state() == HealthDirtyState())
        #expect(try !fixture.settings().healthAuthRevoked)
    }

    @Test func togglesAreRespected() async throws {
        try fixture.save(healthEntry("e"), healthWeight("w"))
        try fixture.updateSettings { $0.healthEnabled = false }
        try await service.markEntryChanged(id: "e")
        try await service.markWeightDeleted(id: "w")
        #expect(await fixture.clock.requested.isEmpty)
        #expect(try fixture.state() == HealthDirtyState())

        try fixture.updateSettings { ($0.healthEnabled, $0.pushNutritionEnabled) = (true, false) }
        try await service.fullHealthSync()
        #expect(await store.log.isEmpty, "changes made while off are not written on connect")
        #expect(await store.deleted.isEmpty)

        try await service.markEntryChanged(id: "e")
        try await service.markWeightChanged(id: "w")
        try await service.flush()
        #expect(await store.log == ["save w"])
        #expect(try fixture.state().writes == HealthDirtySet(food_entries: ["e"]))

        try await service.markWeightChanged(id: "w")
        try fixture.updateSettings { ($0.pushNutritionEnabled, $0.weightSyncEnabled) = (true, false) }
        try await service.flush()
        #expect(await store.log == ["save w", "save e"])
        #expect(try fixture.state().writes == HealthDirtySet(weight_entries: ["w"]))
    }

    @Test func editDuringWriteStaysDirty() async throws {
        try fixture.save(healthWeight("w"))
        try await service.markWeightChanged(id: "w")
        await store.duringNextSave { [service] in try? await service.markWeightChanged(id: "w") }
        try await service.flush()
        #expect(try fixture.state().writes.weight_entries == ["w"])
    }

    @Test func changeAfterDeleteCancelsTheDelete() async throws {
        try await service.markWeightDeleted(id: "w")
        try await service.markWeightChanged(id: "w")
        #expect(try fixture.state() == HealthDirtyState(writes: HealthDirtySet(weight_entries: ["w"])))
        try await service.clearDirty()
        #expect(try fixture.state() == HealthDirtyState())
    }
}
