import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

extension NutritionAPITests {
    struct SyncPushRemoteTests {
        private let row = DocumentRow(Document(date: "20260115", content: "tea", lastModified: .now), userID: "u")

        private func query() throws -> [String: String] {
            let url = try #require(StubURLProtocol.lastRequest?.url)
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        }

        @Test func upsertMergesOnTheConflictColumns() async throws {
            try await SupabaseSyncRemote(client: stubClient(.http(201, ""))).upsert([row], into: .documents, onConflict: "user_id,date")
            let request = try #require(StubURLProtocol.lastRequest)
            #expect(request.httpMethod == "POST" && request.url?.path() == "/rest/v1/documents")
            #expect(try query()["on_conflict"] == "user_id,date")
            #expect(request.value(forHTTPHeaderField: "Prefer")?.contains("resolution=merge-duplicates") == true)
        }

        @Test func tombstonePatchesOnlyDeletedAt() async throws {
            let date = Date(timeIntervalSince1970: 1_768_465_800)
            try await SupabaseSyncRemote(client: stubClient(.http(204, "")))
                .setDeletedAt(date, in: .documents, match: ["user_id": "u", "date": "20260115"])
            #expect(StubURLProtocol.lastRequest?.httpMethod == "PATCH")
            #expect(try query() == ["user_id": "eq.u", "date": "eq.20260115"])
            #expect(StubURLProtocol.lastBody == ["deleted_at": "2026-01-15T08:30:00.000Z"])
        }

        /// SyncPusher relies on this to skip per-row retries while offline.
        @Test func offlineSurfacesAsURLError() async {
            await #expect(throws: URLError.self) {
                try await SupabaseSyncRemote(client: stubClient(.failure(.notConnectedToInternet))).upsert([row], into: .documents, onConflict: "id")
            }
        }
    }
}
