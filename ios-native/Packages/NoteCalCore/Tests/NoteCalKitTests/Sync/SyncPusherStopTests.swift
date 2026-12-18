import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

@Suite final class SyncPusherStopTests {
    private let suite = "SyncPusherStopTests-\(UUID().uuidString)"
    private let remote = FakeRemote()
    private let clock = CancellableClock()
    private let pusher: SyncPusher

    init() async throws {
        let container = try NoteCalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        context.insert(healthEntry("1"))
        try context.save()
        pusher = SyncPusher(container: container, remote: remote, defaults: try #require(UserDefaults(suiteName: suite)),
                            sleep: { [clock] in try await clock.sleep($0) })
        try await pusher.setUser("u")
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    private func dirty() throws -> [String] { try SyncState.load(from: #require(UserDefaults(suiteName: suite))).dirty[.foodEntries] }

    @Test func cancelPendingStopsTheDebounceAndKeepsTheMark() async throws {
        try await pusher.markDirty(table: .foodEntries, id: "1")
        await pusher.cancelPending()
        try await clock.advance()
        #expect(await remote.upserts.isEmpty)
        #expect(try dirty() == ["1"])
    }

    enum Next: CaseIterable { case nothing, edit, delete }

    @Test(arguments: Next.allCases) func cancelPendingWaitsForEveryRequest(next: Next) async throws {
        let (sending, started) = AsyncStream<Void>.makeStream()
        let (ending, ended) = AsyncStream<Void>.makeStream()
        await remote.duringUpsert {
            started.yield()
            // Ignores the cancellation, like a request the server has already received.
            await Task.detached { try? await Task.sleep(for: .milliseconds(50)) }.value
            ended.yield()
        }
        try await clock.advance()
        try await pusher.markDirty(table: .foodEntries, id: "1")
        for await _ in sending { break }
        switch next {
        case .nothing: break
        case .edit: try await pusher.markDirty(table: .foodEntries, id: "1")
        case .delete: try await pusher.pushDelete(table: .foodEntries, id: "1")
        }
        await pusher.cancelPending()
        ended.finish()
        var count = 0
        for await _ in ending { count += 1 }
        #expect(await remote.upserts.count == count)
        #expect(try dirty() == (next == .delete ? [] : ["1"]))
    }
}
