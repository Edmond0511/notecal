import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private actor SlowPhotoStorage: PhotoStorage {
    struct Rejected: Error {}
    private(set) var uploads = 0
    let rejects: Bool
    nonisolated let (started, continuation) = AsyncStream<Void>.makeStream()

    init(rejects: Bool) { self.rejects = rejects }

    func upload(_ jpeg: Data, to path: String) async throws {
        uploads += 1
        continuation.yield()
        if rejects { throw Rejected() }
        try await Task.sleep(for: .seconds(3600))
    }
    func download(_ path: String) -> Data { Data() }
    func remove(_ paths: [String]) {}
}

@Suite final class PhotoSyncStopTests {
    private let suite = "PhotoSyncStopTests-\(UUID().uuidString)"
    private let root = URL.temporaryDirectory.appending(path: "PhotoSyncStopTests-\(UUID().uuidString)")
    private let clock = CancellableClock()

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    private func service(_ storage: SlowPhotoStorage) async throws -> PhotoSyncService {
        let store = PhotoStore(directory: root.appending(path: "photos"), cacheDirectory: root.appending(path: "cache"))
        let container = try NoteCalStore.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let photos = try [store.save(jpeg: Data([1])), store.save(jpeg: Data([2]))]
        context.insert(WeightEntryRecord(WeightEntry(id: "w", date: "20260115", weightKg: 80, photoUris: photos, createdAt: .now)))
        try context.save()
        let service = PhotoSyncService(container: container, storage: storage, store: store, defaults: try #require(UserDefaults(suiteName: suite)),
                                       sleep: { [clock] in try await clock.sleep($0) }, markDirty: { _ in })
        try await service.setUser("u")
        return service
    }

    private func queued() throws -> [PhotoUpload] {
        let data = try #require(UserDefaults(suiteName: suite)?.data(forKey: PhotoSyncService.queueKey))
        return try NoteCalJSON.decoder.decode([PhotoUpload].self, from: data)
    }

    @Test func stopCancelsTheRetry() async throws {
        let storage = SlowPhotoStorage(rejects: true)
        let service = try await service(storage)
        await service.flush()
        await service.stop()
        try await clock.advance()
        #expect(await storage.uploads == 2)
        #expect(try queued().count == 2)
    }

    @Test(.timeLimit(.minutes(1))) func stopEndsARunningUploadWithoutUsingARetry() async throws {
        let storage = SlowPhotoStorage(rejects: false)
        let service = try await service(storage)
        let flush = Task { await service.flush() }
        for await _ in storage.started { break }
        await service.stop()
        await flush.value
        #expect(await storage.uploads == 1)
        #expect(try queued().map(\.retryCount) == [0, 0])
    }
}
