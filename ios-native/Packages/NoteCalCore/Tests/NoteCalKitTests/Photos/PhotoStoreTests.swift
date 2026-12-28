import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

@Suite final class PhotoStoreTests {
    private let root = URL.temporaryDirectory.appending(path: "PhotoStoreTests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: root) }

    private func store(container: String = "a") -> PhotoStore {
        PhotoStore(directory: root.appending(path: "\(container)/photos"), cacheDirectory: root.appending(path: "\(container)/cache"))
    }

    @Test func savedPhotosGetDistinctLocalReferences() throws {
        let (first, second) = (try store().save(jpeg: Data("1".utf8)), try store().save(jpeg: Data("2".utf8)))
        #expect(first != second && PhotoStore.isLocal(first) && first.hasSuffix(".jpg"))
        #expect(try Data(contentsOf: #require(store().fileURL(for: first))) == Data("1".utf8))
    }

    @Test func referencesSurviveAContainerMove() throws {
        let reference = try store().save(jpeg: Data("1".utf8))
        try FileManager.default.moveItem(at: root.appending(path: "a"), to: root.appending(path: "b"))
        #expect(store().fileURL(for: reference) == nil)
        #expect(try Data(contentsOf: #require(store(container: "b").fileURL(for: reference))) == Data("1".utf8))
    }

    @Test func photosStayOutOfBackups() throws {
        _ = try store().save(jpeg: Data("1".utf8))
        #expect(try isExcludedFromBackup(root.appending(path: "a/photos")))
    }

    @Test func photosFromEarlierVersionsStayOutOfBackups() throws {
        let photos = root.appending(path: "a/photos")
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        #expect(try !isExcludedFromBackup(photos))
        _ = store()
        #expect(try isExcludedFromBackup(photos))
    }

    @Test func referenceKinds() {
        #expect(["file:///a.jpg", "ph://1/L0", "/a.jpg"].allSatisfy { PhotoStore.isLocal($0) && !PhotoStore.isStoragePath($0) })
        #expect(PhotoStore.isStoragePath("u/w/1-abc.jpg") && !PhotoStore.isStoragePath("a.jpg"))
        let legacy = WeightEntry(id: "w", date: "20260115", weightKg: 80, photoUri: "file:///a.jpg", createdAt: .now)
        #expect(legacy.photoReferences == ["file:///a.jpg"])
    }
}

extension NutritionAPITests {
    struct PhotoStorageRemoteTests {
        private func storage(_ reply: StubURLProtocol.Reply) -> SupabasePhotoStorage { SupabasePhotoStorage(client: stubClient(reply)) }

        @Test func uploadPostsToTheBucket() async throws {
            try await storage(.http(200, #"{"Key":"weight-photos/u/w/1.jpg","Id":"1"}"#)).upload(Data("x".utf8), to: "u/w/1.jpg")
            let request = try #require(StubURLProtocol.lastRequest)
            #expect(request.httpMethod == "POST" && request.url?.path() == "/storage/v1/object/weight-photos/u/w/1.jpg")
            #expect(request.value(forHTTPHeaderField: "x-upsert") == "false")
        }

        @Test func downloadSignsFor300Seconds() async {
            await #expect(throws: (any Error).self) { try await storage(.http(400, #"{"message":"no"}"#)).download("u/w/1.jpg") }
            #expect(StubURLProtocol.lastRequest?.url?.path() == "/storage/v1/object/sign/weight-photos/u/w/1.jpg")
            #expect(StubURLProtocol.lastBody?["expiresIn"] as? Int == 300)
        }

        /// One stub reply answers both the signing request and the download of the signed URL.
        @Test func downloadFetchesTheSignedURL() async throws {
            let reply = #"{"signedURL":"/object/sign/weight-photos/u/w/1.jpg?token=t"}"#
            let session = StubURLProtocol.session(reply: .http(200, reply))
            let config = NoteCalConfig(supabaseURL: URL(string: "https://stub.supabase.co")!, supabaseAnonKey: "anon",
                                       revenueCatKey: "", googleIOSClientID: "", googleWebClientID: "")
            let storage = SupabasePhotoStorage(client: SupabaseProvider.makeClient(config: config, session: session), session: session)
            #expect(try await storage.download("u/w/1.jpg") == Data(reply.utf8))
            let request = try #require(StubURLProtocol.lastRequest)
            #expect(request.httpMethod == "GET" && request.url?.query() == "token=t")
        }

        /// PhotoSyncService relies on this to keep retries while offline.
        @Test func offlineSurfacesAsURLError() async {
            await #expect(throws: URLError.self) {
                try await storage(.failure(.notConnectedToInternet)).upload(Data("x".utf8), to: "u/w/1.jpg")
            }
        }
    }
}
