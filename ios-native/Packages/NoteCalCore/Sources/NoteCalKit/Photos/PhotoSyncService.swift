import Foundation
import NoteCalCore
import os
import SwiftData

/// Same JSON shape as RN `photo-upload-queue`.
struct PhotoUpload: Codable, Equatable, Sendable {
    var localUri: String
    var entryId: String
    var photoIndex: Int
    var retryCount = 0

    var key: [String] { [entryId, localUri] }
}

/// Uploads weight photos and caches remote ones. Save the model context before calling `queueUploads`.
public actor PhotoSyncService {
    static let queueKey = "photo-upload-queue"
    static let cacheMapKey = "photo-cache-map"
    static let maxRetries = 3
    private static let maxDownloads = 3
    private static let logger = Logger(subsystem: "NoteCal", category: "photos")

    private let container: ModelContainer
    private let storage: any PhotoStorage
    private let store: PhotoStore
    private let defaults: UserDefaults
    private let sleep: @Sendable (Duration) async throws -> Void
    private let markDirty: @Sendable (_ weightID: String) async throws -> Void
    private var userID: String?
    private var running: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?

    public init(container: ModelContainer, storage: any PhotoStorage, store: PhotoStore = PhotoStore(), defaults: sending UserDefaults = .standard,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                markDirty: @escaping @Sendable (_ weightID: String) async throws -> Void) {
        (self.container, self.storage, self.store, self.defaults) = (container, storage, store, defaults)
        (self.sleep, self.markDirty) = (sleep, markDirty)
    }

    /// Signing in queues every photo that is still only local. Call `flush` afterwards.
    public func setUser(_ id: String?) throws {
        if id != userID { retryTask?.cancel() }
        userID = id
        guard id != nil else { return }
        for record in try ModelContext(container).fetch(FetchDescriptor<WeightEntryRecord>()) { queueUploads(for: record.value) }
    }

    /// Signs out, then waits for the running upload to end. Unfinished photos stay queued.
    public func stop() async {
        userID = nil
        retryTask?.cancel()
        running?.cancel()
        await running?.value
        await retryTask?.value
    }

    /// Call after a weight is added or edited, then `flush`.
    public func queueUploads(weightID: String) throws {
        if let record = try weight(weightID, in: ModelContext(container)) { queueUploads(for: record.value) }
    }

    /// Call at launch, on foreground and on reconnect. Failures are retried with growing delays.
    public func flush() async {
        guard running == nil else { return }
        let task = Task {
            await uploadQueue()
            running = nil
        }
        running = task
        await task.value
    }

    private func uploadQueue() async {
        var attempted: Set<[String]> = []
        var retryDelay: Duration?
        // Reread each time, so photos queued during an upload are sent too.
        while let userID, let item = queue.first(where: { !attempted.contains($0.key) }) {
            do {
                try await upload(item, userID: userID)
                queue.removeAll { $0.key == item.key }
            } catch {
                guard self.userID == userID else { continue }
                Self.logger.warning("Photo upload failed: \(error.localizedDescription)")
                // Being offline must not use up the retries; the reconnect flush picks these up.
                if !(error is URLError || error is CancellationError) {
                    if let delay = recordFailure(item) { retryDelay = max(retryDelay ?? delay, delay) }
                }
            }
            attempted.insert(item.key)
        }
        guard let retryDelay, userID != nil else { return }
        retryTask?.cancel()
        retryTask = Task {
            do {
                try await sleep(retryDelay)
                try Task.checkCancellation()
            } catch { return }
            await flush()
        }
    }

    /// A file URL that can be displayed, downloaded first if needed. Nil for a local photo that is not on this device.
    public func resolve(_ reference: String) async throws -> URL? {
        if PhotoStore.isLocal(reference) { return store.fileURL(for: reference) }
        if let url = cacheMap[reference].flatMap(store.fileURL) { return url }
        let url = try store.cache(try await storage.download(reference), for: reference)
        cacheMap[reference] = url.absoluteString
        return url
    }

    /// Prefetches remote photos, for use after a weight pull. Local references are ignored.
    public func ensureCached(paths: [String]) async {
        let paths = Array(Set(paths.filter(PhotoStore.isStoragePath)))
        for start in stride(from: 0, to: paths.count, by: Self.maxDownloads) {
            await withTaskGroup(of: Void.self) { group in
                for path in paths[start...].prefix(Self.maxDownloads) {
                    group.addTask {
                        do { _ = try await self.resolve(path) } catch { Self.logger.warning("Photo prefetch failed: \(error.localizedDescription)") }
                    }
                }
            }
        }
    }

    /// For photos removed from a weight, or all photos of a deleted weight. Remote failures are only logged, as in RN.
    public func delete(_ references: [String]) async {
        for reference in references {
            let local = PhotoStore.isLocal(reference) ? reference : cacheMap[reference]
            guard let url = local.flatMap(store.fileURL) else { continue }
            do { try FileManager.default.removeItem(at: url) } catch { Self.logger.warning("Photo file delete failed: \(error.localizedDescription)") }
        }
        let paths = references.filter(PhotoStore.isStoragePath)
        cacheMap = cacheMap.filter { !paths.contains($0.key) }
        await removeRemote(paths)
    }

    private func queueUploads(for weight: WeightEntry) {
        var queue = queue
        for (index, reference) in weight.photoReferences.enumerated() where PhotoStore.isLocal(reference) {
            let item = PhotoUpload(localUri: reference, entryId: weight.id, photoIndex: index)
            if !queue.contains(where: { $0.key == item.key }) { queue.append(item) }
        }
        self.queue = queue
    }

    /// Returns normally when the item is finished, including when there is nothing left to upload.
    private func upload(_ item: PhotoUpload, userID: String) async throws {
        guard try weight(item.entryId, in: ModelContext(container))?.value.photoReferences.contains(item.localUri) == true else { return }
        // The photo may be on another device that has not uploaded it yet, so the weight keeps its reference.
        guard let file = store.fileURL(for: item.localUri) else { return }
        // The storage policy compares with the lowercase Postgres uuid.
        let name = "\(Int(Date.now.timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(6).lowercased()).jpg"
        let path = "\(userID.lowercased())/\(item.entryId)/\(name)"
        try await storage.upload(Data(contentsOf: file), to: path)
        guard self.userID == userID else { throw CancellationError() }
        if try await replace(item, with: path) {
            cacheMap[path] = item.localUri
        } else {
            await removeRemote([path])
        }
    }

    /// Returns false if the weight no longer has the photo, which can happen during the upload.
    private func replace(_ item: PhotoUpload, with path: String) async throws -> Bool {
        let context = ModelContext(container)
        guard let record = try weight(item.entryId, in: context), record.value.photoReferences.contains(item.localUri) else { return false }
        let references = record.value.photoReferences.map { $0 == item.localUri ? path : $0 }
        (record.photoUri, record.photoUris) = (nil, references)
        try context.save()
        do { try await markDirty(item.entryId) } catch { Self.logger.error("Could not mark a weight dirty: \(error.localizedDescription)") }
        return true
    }

    /// Returns the delay before the next try, or nil once the item is dropped. The next sign-in scan queues it again.
    private func recordFailure(_ item: PhotoUpload) -> Duration? {
        guard let index = queue.firstIndex(where: { $0.key == item.key }) else { return nil }
        guard item.retryCount < Self.maxRetries else {
            queue.remove(at: index)
            return nil
        }
        queue[index].retryCount += 1
        return .seconds(2 << item.retryCount)
    }

    private func removeRemote(_ paths: [String]) async {
        guard !paths.isEmpty else { return }
        do { try await storage.remove(paths) } catch { Self.logger.warning("Photo delete failed: \(error.localizedDescription)") }
    }

    private func weight(_ id: String, in context: ModelContext) throws -> WeightEntryRecord? {
        try context.fetch(FetchDescriptor(predicate: #Predicate<WeightEntryRecord> { $0.id == id })).first
    }

    private var queue: [PhotoUpload] {
        get { read(Self.queueKey) ?? [] }
        set { write(newValue, Self.queueKey) }
    }

    /// Storage path to local file URI, the RN `photo-cache-map` shape.
    private var cacheMap: [String: String] {
        get { read(Self.cacheMapKey) ?? [:] }
        set { write(newValue, Self.cacheMapKey) }
    }

    /// Unreadable data counts as empty, as in RN: the sign-in scan and new downloads rebuild it.
    private func read<T: Decodable>(_ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do { return try NoteCalJSON.decoder.decode(T.self, from: data) } catch {
            Self.logger.error("Could not read \(key): \(error.localizedDescription)")
            return nil
        }
    }

    private func write(_ value: some Encodable, _ key: String) {
        do { defaults.set(try NoteCalJSON.encoder.encode(value), forKey: key) } catch {
            Self.logger.error("Could not save \(key): \(error.localizedDescription)")
        }
    }
}
