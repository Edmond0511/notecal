import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

/// Holds every sleep until `advance`. Unlike `HealthSyncClock`, a cancelled sleep ends at once, as with `Task.sleep`.
actor CancellableClock {
    private(set) var requested: [Duration] = []
    private var hasAdvanced = false

    func sleep(_ duration: Duration) async throws {
        requested.append(duration)
        while !hasAdvanced { try await Task.sleep(for: .milliseconds(1)) }
    }

    /// Ends every sleep and leaves time for the work behind it.
    func advance() async throws {
        hasAdvanced = true
        try await Task.sleep(for: .milliseconds(50))
    }
}

@Suite final class HealthSyncStopTests {
    private let suite = "HealthSyncStopTests-\(UUID().uuidString)"
    private let container: ModelContainer
    private let store = FakeHealthSyncStore()
    private let clock = CancellableClock()
    private let service: HealthSyncService

    init() throws {
        container = try NoteCalStore.makeContainer(inMemory: true)
        service = HealthSyncService(container: container, client: HealthClient(store: store), defaults: try #require(UserDefaults(suiteName: suite)),
                                    sleep: { [clock] in try await clock.sleep($0) })
        var settings = HealthSettings()
        settings.healthEnabled = true
        try settings.save(to: #require(UserDefaults(suiteName: suite)))
        let context = ModelContext(container)
        for id in ["1", "2"] { context.insert(healthWeight(id)) }
        try context.save()
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    private func state() throws -> HealthDirtyState { try HealthDirtyStore(defaults: #require(UserDefaults(suiteName: suite))).load() }

    @Test func stopCancelsTheDebounceAndKeepsTheMarks() async throws {
        try await service.markWeightChanged(id: "1")
        await service.stop()
        try await service.markWeightChanged(id: "2")
        try await clock.advance()
        #expect(await store.log.isEmpty)
        #expect(try state().writes[.weight_entries] == ["1", "2"])
    }

    @Test func stopFinishesTheCurrentWriteAndSkipsTheRest() async throws {
        let (saving, started) = AsyncStream<Void>.makeStream()
        await store.duringNextSave {
            started.yield()
            try? await Task.sleep(for: .milliseconds(50))
        }
        for id in ["1", "2"] { try await service.markWeightChanged(id: id) }
        let flush = Task { [service] in try await service.flush() }
        for await _ in saving { break }
        await service.stop()
        #expect(await store.log == ["save 1"])
        try await flush.value
        #expect(await store.log == ["save 1"])
        #expect(try state().writes[.weight_entries] == ["2"])
        #expect(try state().failures.isEmpty)
    }
}
