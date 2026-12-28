import Foundation
import NoteCalCore

/// Photo files on disk. A stored reference is either a local `file://` URI or a storage path.
public struct PhotoStore: Sendable {
    private let directory: URL
    private let cacheDirectory: URL

    /// `cacheDirectory` is also where the RN app kept its photos.
    public init(directory: URL = .applicationSupportDirectory.appending(path: "photos"),
                cacheDirectory: URL = .cachesDirectory.appending(path: "weight-photos")) {
        (self.directory, self.cacheDirectory) = (directory, cacheDirectory)
        // Covers photos saved by earlier versions.
        if FileManager.default.fileExists(atPath: directory.path) { FileManager.default.excludeFromBackup(directory) }
    }

    public static func isLocal(_ reference: String) -> Bool {
        ["file://", "ph://", "/"].contains(where: reference.hasPrefix)
    }

    public static func isStoragePath(_ reference: String) -> Bool { !isLocal(reference) && reference.contains("/") }

    /// Returns the reference to store in `WeightEntry.photoUris`.
    public func save(jpeg: Data) throws -> String {
        try write(jpeg, named: "local_\(UUID().uuidString).jpg", in: directory).absoluteString
    }

    /// Nil when this device does not have the file.
    public func fileURL(for reference: String) -> URL? {
        guard Self.isLocal(reference), let name = URL(string: reference)?.lastPathComponent else { return nil }
        // Matched by name, because the app container path in a saved reference changes on app updates.
        return [directory, cacheDirectory].map { $0.appending(path: name) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    func cache(_ data: Data, for storagePath: String) throws -> URL {
        try write(data, named: storagePath.replacingOccurrences(of: "/", with: "_"), in: cacheDirectory)
    }

    private func write(_ data: Data, named name: String, in directory: URL) throws -> URL {
        try FileManager.default.createDirectoryExcludedFromBackup(at: directory)
        let url = directory.appending(path: name)
        try data.write(to: url, options: .atomic)
        return url
    }
}

extension WeightEntry {
    /// Includes the legacy single photo.
    public var photoReferences: [String] { photoUris ?? photoUri.map { [$0] } ?? [] }
}
