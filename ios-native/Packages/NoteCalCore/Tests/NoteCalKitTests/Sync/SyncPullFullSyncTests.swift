import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private let date = Date(timeIntervalSince1970: 1_768_465_800)

private func makeDefaults(_ suite: String) throws -> sending UserDefaults { try #require(UserDefaults(suiteName: suite)) }

private actor Gate {
    private(set) var arrivals = 0
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        arrivals += 1
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

@MainActor @Suite final class SyncPullFullSyncTests {
    private let suite = "SyncPullFullSyncTests-\(UUID().uuidString)"
    private let container: ModelContainer
    private let remote = FakeRemote()
    private let service: SyncService

    init() async throws {
        container = try NoteCalStore.makeContainer(inMemory: true)
        let pusher = SyncPusher(container: container, remote: remote, defaults: try makeDefaults(suite))
        service = SyncService(container: container, remote: remote, pusher: pusher, defaults: try makeDefaults(suite))
        let context = ModelContext(container)
        context.insert(DocumentRecord(Document(date: "20260115", content: "local", lastModified: date)))
        try context.save()
        try await service.setUser("u")
    }

    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    private func state() throws -> SyncState { try SyncState.load(from: makeDefaults(suite)) }

    private func documents() throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<DocumentRecord>()).map(\.content).sorted()
    }

    private func serveNewDocument() async {
        await remote.serve([DocumentRow(Document(date: "20260116", content: "remote", lastModified: date), userID: "u")], from: .documents)
    }

    /// Starts a sync and returns once its first download is blocked on the gate.
    private func startBlockedSync() async -> (Gate, Task<Void, Never>) {
        let gate = Gate()
        await remote.duringFetch { await gate.wait() }
        let sync = Task { await service.fullSync() }
        while await gate.arrivals == 0 { await Task.yield() }
        return (gate, sync)
    }

    @Test func firstSyncPushesAllLocalDataThenPulls() async throws {
        await serveNewDocument()
        #expect(!service.firstSyncDone)
        await service.fullSync()
        #expect(await remote.upserts.map(\.table) == [.documents])
        #expect(try documents() == ["local", "remote"])
        #expect(try state().dirty == DirtySet() && state().lastPull != nil)
        #expect(service.firstSyncDone)

        await service.fullSync()
        #expect(await remote.upserts.count == 1, "later syncs push only dirty items")
    }

    @Test func overlappingSyncReturnsAtOnce() async throws {
        let (gate, sync) = await startBlockedSync()
        await service.fullSync()
        #expect(!service.firstSyncDone)
        await gate.open()
        await sync.value
        #expect(await gate.arrivals == 6)
        #expect(service.firstSyncDone)
    }

    @Test func userMismatchAborts() async throws {
        await remote.setSession(.success("someone-else"))
        await service.fullSync()
        #expect(await remote.upserts.isEmpty)
        #expect(await remote.fetches.isEmpty)
        #expect(try state() == SyncState())
        #expect(service.firstSyncDone)
    }

    @Test func unverifiableSessionStillSyncs() async throws {
        await remote.setSession(.failure(URLError(.notConnectedToInternet)))
        await service.fullSync()
        #expect(await remote.fetches.count == 6)
    }

    @Test func signOutDuringASyncDiscardsItsResults() async throws {
        await serveNewDocument()
        let (gate, sync) = await startBlockedSync()
        // Once the flag is visible here, `setUser` has cancelled the sync: it keeps the main actor until it waits for it.
        var signOutStarted = false
        let signOut = Task {
            signOutStarted = true
            try await service.setUser(nil)
        }
        while !signOutStarted { await Task.yield() }
        await gate.open()
        try await signOut.value
        await sync.value
        #expect(try documents() == ["local"])
        #expect(try state() == SyncState())
        #expect(!service.firstSyncDone)
    }
}
