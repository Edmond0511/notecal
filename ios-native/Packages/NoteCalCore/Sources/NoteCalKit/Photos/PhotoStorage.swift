import Foundation
import Supabase

public enum PhotoError: Error, Equatable {
    case downloadFailed(status: Int?)
}

public protocol PhotoStorage: Sendable {
    func upload(_ jpeg: Data, to path: String) async throws
    func download(_ path: String) async throws -> Data
    func remove(_ paths: [String]) async throws
}

public struct SupabasePhotoStorage: PhotoStorage {
    private static let signedURLSeconds = 300

    private let client: SupabaseClient
    private let session: URLSession
    private var bucket: StorageFileApi { client.storage.from("weight-photos") }

    public init(client: SupabaseClient, session: URLSession = .shared) { (self.client, self.session) = (client, session) }

    public func upload(_ jpeg: Data, to path: String) async throws {
        _ = try await bucket.upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: false))
    }

    public func download(_ path: String) async throws -> Data {
        let url = try await bucket.createSignedURL(path: path, expiresIn: Self.signedURLSeconds)
        let (data, response) = try await session.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200 else { throw PhotoError.downloadFailed(status: status) }
        return data
    }

    public func remove(_ paths: [String]) async throws { _ = try await bucket.remove(paths: paths) }
}
