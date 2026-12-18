import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@MainActor struct UserServicesStopTests {
    private struct Rejected: Error {}
    private let fixture: AppSessionFixture
    private let clock = CancellableClock()

    init() async { fixture = await AppSessionFixture() }

    private func makeServices() async throws -> UserServices {
        let dependencies = fixture.makeDependencies()
        let services = try UserServices(userID: userA, backend: dependencies.makeBackend(), dependencies: dependencies,
                                        sleep: { [clock] in try await clock.sleep($0) }, isPro: { false })
        try await services.setUser()
        return services
    }

    @Test func pendingJobsDoNotRunAfterStopAndResumeAtTheNextSignIn() async throws {
        let services = try await makeServices()
        try fixture.enableHealth(for: userA)
        try fixture.saveWeight("w", photos: [fixture.photoStore.save(jpeg: Data([1]))], in: services.container)
        await fixture.photos.fail(with: Rejected())
        try await services.photos.queueUploads(weightID: "w")
        await services.photos.flush()
        try await services.pusher.markDirty(table: .weightEntries, id: "w")
        try await services.health.markWeightChanged(id: "w")
        try await eventually { await clock.requested.sorted() == [.milliseconds(1500), .seconds(2), .seconds(2)] }

        try await services.stop()
        await fixture.photos.fail(with: nil)
        try await clock.advance()
        #expect(await fixture.health.log.isEmpty)
        #expect(await fixture.health.deleted.isEmpty)
        #expect(await fixture.remote.upserts.isEmpty)
        #expect(await fixture.photos.uploads.count == 1, "only the try before the stop")
        #expect(try fixture.state(userA).dirty.weight_entries == ["w"])

        let next = try await makeServices()
        next.startInitialSync()
        await next.finishInitialSync()
        #expect(await fixture.remote.upserts.first?.rows.first?["id"] == "w")
        #expect(await fixture.health.log == ["save w"])
        #expect(await fixture.photos.uploads.count == 2)
        await next.stopHealthSync()
        try await next.stop()
    }

    @Test func triggersAfterStopDoNothing() async throws {
        let services = try await makeServices()
        try fixture.enableHealth(for: userA)
        try saveEntry("1", "egg", .error, reason: .entitlement_required, in: services.container)
        await fixture.health.setSamples([HealthWeightSample(uuid: "H", externalUUID: nil, weightKg: 70, date: .now)])
        try await services.stop()

        await services.catchUp()
        await services.retryBlockedEntries()
        fixture.health.notifyWeightChange()
        try await clock.advance()
        #expect(await fixture.health.reads.isEmpty)
        #expect(await fixture.resolver.texts.isEmpty)
        #expect(try storedEntry("1", in: services.container).status == .error)
        #expect(try ModelContext(services.container).fetch(FetchDescriptor<WeightEntryRecord>()).isEmpty)
    }

    @Test func entryResolvedDuringStopStaysDirty() async throws {
        let container = try fixture.stores.open(userA)
        let queue = NutritionQueue(resolver: fixture.resolver, cache: NutritionCache(defaults: fixture.stores.defaults(for: userA)),
                                   isPro: { false }, reconcile: { false })
        var (isReporting, hasReported) = (false, false)
        let pending = PendingEntries(container: container, queue: queue, defaults: fixture.stores.defaults(for: userA), userID: userA) { _ in
            isReporting = true
            try? await Task.sleep(for: .milliseconds(50))
            hasReported = true
        }
        await fixture.resolver.open()
        try saveEntry("1", "egg", in: container)
        try await pending.enqueueAll()
        try await eventually { isReporting }
        await pending.stop()
        #expect(hasReported)
    }
}
