import Foundation
import NoteCalCore
import SwiftData
import Testing
@testable import NoteCalKit

private struct Rejected: Error {}

private actor FakePhotoStorage: PhotoStorage {
    private(set) var files: [String: Data] = [:]
    private(set) var downloads: [String] = []
    private(set) var removed: [String] = []
    private(set) var attempts = 0
    private var failure: (any Error)?
    private var onUpload: (@Sendable () async throws -> Void)?

    func fail(_ error: (any Error)?) { failure = error }
    func put(_ path: String) { files[path] = Data(path.utf8) }
    func duringNextUpload(_ body: @escaping @Sendable () async throws -> Void) { onUpload = body }

    func upload(_ jpeg: Data, to path: String) async throws {
        attempts += 1
        let body = onUpload
        onUpload = nil
        try await body?()
        if let failure { throw failure }
        files[path] = jpeg
    }

    func download(_ path: String) throws -> Data {
        downloads.append(path)
        guard let data = files[path] else { throw PhotoError.downloadFailed(status: 404) }
        return data
    }

    func remove(_ paths: [String]) { removed += paths }
}

private actor Log {
    private(set) var dirty: [String] = []
    private(set) var delays: [Duration] = []
    func markDirty(_ id: String) { dirty.append(id) }
    func add(_ delay: Duration) { delays.append(delay) }
}

@Suite final class PhotoSyncServiceTests {
    private let suite = "PhotoSyncServiceTests-\(UUID().uuidString)"
    private let root = URL.temporaryDirectory.appending(path: "PhotoSyncServiceTests-\(UUID().uuidString)")
    private let container: ModelContainer
    private let storage = FakePhotoStorage()
    private let log = Log()
    private let store: PhotoStore

    init() throws {
        container = try NoteCalStore.makeContainer(inMemory: true)
        store = PhotoStore(directory: root.appending(path: "photos"), cacheDirectory: root.appending(path: "cache"))
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    /// Retries wait forever unless `runsRetries`.
    private func service(runsRetries: Bool = false) throws -> PhotoSyncService {
        PhotoSyncService(container: container, storage: storage, store: store, defaults: try #require(UserDefaults(suiteName: suite)),
                         sleep: { [log] in
                             await log.add($0)
                             if !runsRetries { try await Task.sleep(for: .seconds(3600)) }
                         }, markDirty: { [log] in await log.markDirty($0) })
    }

    private func saveWeight(_ references: [String]?, legacy: String? = nil) throws {
        let context = ModelContext(container)
        context.insert(WeightEntryRecord(WeightEntry(id: "w", date: "20260115", weightKg: 80, photoUri: legacy, photoUris: references, createdAt: .now)))
        try context.save()
    }

    private func weight() throws -> WeightEntry {
        try #require(ModelContext(container).fetch(FetchDescriptor<WeightEntryRecord>()).first).value
    }

    private func queue() throws -> [PhotoUpload] {
        let data = try #require(UserDefaults(suiteName: suite)?.data(forKey: PhotoSyncService.queueKey))
        return try NoteCalJSON.decoder.decode([PhotoUpload].self, from: data)
    }

    private func waitUntil(_ condition: () async throws -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while try await !condition() {
            try #require(ContinuousClock.now < deadline, "timed out")
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func uploadRewritesTheReferenceAndMarksDirty() async throws {
        let local = try store.save(jpeg: Data("1".utf8))
        try saveWeight(["u/w/old.jpg", local])
        let service = try service()
        try await service.setUser("ABC")
        await service.flush()

        let references = try #require(try weight().photoUris)
        #expect(references.count == 2 && references[0] == "u/w/old.jpg")
        #expect(references[1].wholeMatch(of: /abc\/w\/\d{13}-[0-9a-f]{6}\.jpg/) != nil)
        #expect(await storage.files == [references[1]: Data("1".utf8)])
        #expect(await log.dirty == ["w"])
        #expect(try queue().isEmpty)
        #expect(try await service.resolve(references[1]) == store.fileURL(for: local))
        #expect(await storage.downloads.isEmpty)
    }

    @Test func queuePersistsAcrossInstances() async throws {
        let local = try store.save(jpeg: Data("1".utf8))
        try saveWeight(nil, legacy: local)
        let first = try service()
        for _ in 1...2 { try await first.queueUploads(weightID: "w") }
        await first.flush()
        #expect(try queue() == [PhotoUpload(localUri: local, entryId: "w", photoIndex: 0)])

        let second = try service()
        try await second.setUser("u")
        await second.flush()
        #expect(try queue().isEmpty && weight().photoUri == nil && weight().photoUris?.count == 1)
    }

    @Test func retriesBackOffThenDrop() async throws {
        let local = try store.save(jpeg: Data("1".utf8))
        try saveWeight([local])
        await storage.fail(Rejected())
        let service = try service(runsRetries: true)
        try await service.setUser("u")
        await service.flush()
        try await waitUntil { try self.queue().isEmpty }
        #expect(await log.delays == [.seconds(2), .seconds(4), .seconds(8)])
        #expect(await storage.attempts == 4)
        #expect(try weight().photoUris == [local])
    }

    @Test func offlineKeepsTheRetries() async throws {
        try saveWeight([try store.save(jpeg: Data("1".utf8))])
        await storage.fail(URLError(.notConnectedToInternet))
        let service = try service()
        try await service.setUser("u")
        for _ in 1...5 { await service.flush() }
        #expect(try queue().map(\.retryCount) == [0])
        #expect(await log.delays.isEmpty)
    }

    @Test func missingFileLeavesTheWeightUnchanged() async throws {
        try saveWeight(["file:///gone.jpg", "u/w/1.jpg"], legacy: "file:///gone.jpg")
        let before = try weight()
        let service = try service()
        try await service.setUser("u")
        await service.flush()
        #expect(try weight() == before && queue().isEmpty)
        #expect(await log.dirty.isEmpty)
        #expect(await storage.attempts == 0)
    }

    @Test func photoRemovedDuringUploadIsDeletedRemotely() async throws {
        try saveWeight([try store.save(jpeg: Data("1".utf8))])
        await storage.duringNextUpload { [container] in
            let context = ModelContext(container)
            try context.fetch(FetchDescriptor<WeightEntryRecord>()).first?.photoUris = nil
            try context.save()
        }
        let service = try service()
        try await service.setUser("u")
        await service.flush()
        #expect(await storage.removed == Array(storage.files.keys))
        #expect(await storage.attempts == 1)
        #expect(try weight().photoUris == nil)
        #expect(await log.dirty.isEmpty)
    }

    @Test func signOutDuringUploadKeepsTheItemQueued() async throws {
        let local = try store.save(jpeg: Data("1".utf8))
        try saveWeight([local])
        let service = try service()
        await storage.duringNextUpload { try await service.setUser(nil) }
        try await service.setUser("u")
        await service.flush()
        #expect(try weight().photoUris == [local] && queue().map(\.retryCount) == [0])
    }

    @Test func resolveDownloadsOnceThenUsesTheCache() async throws {
        await storage.put("u/w/1.jpg")
        for _ in 1...2 { #expect(try await Data(contentsOf: #require(service().resolve("u/w/1.jpg"))) == Data("u/w/1.jpg".utf8)) }
        #expect(await storage.downloads == ["u/w/1.jpg"])
        try FileManager.default.removeItem(at: #require(try await service().resolve("u/w/1.jpg")))
        _ = try await service().resolve("u/w/1.jpg")
        #expect(await storage.downloads.count == 2)
    }

    @Test func resolveReturnsLocalFilesOrNil() async throws {
        let local = try store.save(jpeg: Data("1".utf8))
        #expect(try await service().resolve(local) == store.fileURL(for: local))
        #expect(try await service().resolve("file:///gone.jpg") == nil)
    }

    @Test func ensureCachedSkipsLocalAndSurvivesFailures() async throws {
        let paths = (1...4).map { "u/w/\($0).jpg" }
        for path in paths { await storage.put(path) }
        let service = try service()
        await service.ensureCached(paths: paths + paths + ["u/w/gone.jpg", "file:///a.jpg"])
        #expect(await storage.downloads.sorted() == paths + ["u/w/gone.jpg"])
        for path in paths { _ = try await service.resolve(path) }
        #expect(await storage.downloads.count == 5)
    }

    @Test func deleteRemovesRemoteAndLocalFiles() async throws {
        let local = try store.save(jpeg: Data("1".utf8))
        await storage.put("u/w/1.jpg")
        let service = try service()
        let cached = try #require(try await service.resolve("u/w/1.jpg"))
        await service.delete([local, "u/w/1.jpg"])
        #expect(await storage.removed == ["u/w/1.jpg"])
        #expect(store.fileURL(for: local) == nil && !FileManager.default.fileExists(atPath: cached.path))
    }
}
