import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

extension NutritionAPITests {
    struct SyncPullRemoteTests {
        private func query() throws -> [String: String] {
            queryItems(try #require(StubURLProtocol.lastRequest?.url))
        }

        private func pagedRemote(rowCount: Int, failingOffset: Int? = nil) -> SupabaseSyncRemote {
            (PagedURLProtocol.rowCount, PagedURLProtocol.failingOffset, PagedURLProtocol.queries) = (rowCount, failingOffset, [])
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [PagedURLProtocol.self]
            let config = NoteCalConfig(supabaseURL: URL(string: "https://stub.supabase.co")!, supabaseAnonKey: "anon",
                                       revenueCatKey: "", googleIOSClientID: "", googleWebClientID: "")
            return SupabaseSyncRemote(client: SupabaseProvider.makeClient(config: config, session: URLSession(configuration: configuration)))
        }

        @Test(arguments: [
            (.foodEntries, "updated_at", "id"), (.customMeals, "updated_at", "id"), (.weightEntries, "updated_at", "id"),
            (.documents, "last_modified", "date"), (.savedEntries, "last_used_at", "id"),
        ] as [(SyncTable, String, String)])
        func incrementalFetchFiltersOnTheChangedColumn(table: SyncTable, column: String, key: String) async throws {
            let remote = SupabaseSyncRemote(client: stubClient(.http(200, "[]")))
            _ = try await remote.fetchChanged(DocumentRow.self, table: table, since: Date(timeIntervalSince1970: 1_768_465_800), userID: "u")
            #expect(StubURLProtocol.lastRequest?.url?.path() == "/rest/v1/\(table.rawValue)")
            #expect(try query() == [
                "select": "*", "user_id": "eq.u", column: "gt.2026-01-15T08:30:00.000Z",
                "order": "\(column).desc.nullslast,\(key).desc.nullslast", "offset": "0", "limit": "1000",
            ])
        }

        // Every stubbed page has an undecodable row, which must still count toward the page size.
        @Test(arguments: [(2500, ["0", "1000", "2000"]), (2000, ["0", "1000", "2000"]), (999, ["0"])])
        func fetchesPagesUntilAShortOne(rowCount: Int, offsets: [String]) async throws {
            let remote = pagedRemote(rowCount: rowCount)
            let rows = try await remote.fetchChanged(
                DocumentRow.self, table: .documents, since: Date(timeIntervalSince1970: 1_768_465_800), userID: "u")
            #expect(rows.map(\.date) == (0..<rowCount).filter { $0 % 1000 != 0 }.map(String.init))
            #expect(PagedURLProtocol.queries == offsets.map {
                ["select": "*", "user_id": "eq.u", "last_modified": "gt.2026-01-15T08:30:00.000Z",
                 "order": "last_modified.desc.nullslast,date.desc.nullslast", "offset": $0, "limit": "1000"]
            })
        }

        @Test func errorMidPagingThrows() async {
            let remote = pagedRemote(rowCount: 2500, failingOffset: 1000)
            await #expect(throws: (any Error).self) {
                try await remote.fetchChanged(DocumentRow.self, table: .documents, since: nil, userID: "u")
            }
            #expect(PagedURLProtocol.queries.map { $0["offset"] } == ["0", "1000"])
        }

        @Test func firstFetchHasNoFilterAndSkipsRowsThatDoNotDecode() async throws {
            let body = #"""
            [{"user_id":"u","date":"20260115","content":null,"last_modified":"2026-01-15T08:30:00+00:00","deleted_at":null},
             {"user_id":"u","date":"20260116","content":"a","last_modified":"2026-01-15T08:30:00+00:00","deleted_at":null},
             {"user_id":"u","date":"20260117","content":"b","last_modified":"2026-01-15T08:30:00.12+00:00","deleted_at":null},
             {"user_id":"u","date":"20260118","content":"c","last_modified":"2026-01-15T08:30:00.123456+00:00","deleted_at":null}]
            """#
            let remote = SupabaseSyncRemote(client: stubClient(.http(200, body)))
            let rows = try await remote.fetchChanged(DocumentRow.self, table: .documents, since: nil, userID: "u")
            #expect(rows.map(\.content) == ["a", "b", "c"])
            #expect(try query()["last_modified"] == nil)
        }

        @Test func goalsFetchIsNeverFilteredByTime() async throws {
            let goals = try await SupabaseSyncRemote(client: stubClient(.http(200, "[]"))).fetchGoals(userID: "u")
            #expect(goals == nil)
            #expect(try query() == ["select": "*", "user_id": "eq.u"])
        }
    }
}

private func queryItems(_ url: URL) -> [String: String] {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
}

private final class PagedURLProtocol: URLProtocol {
    // Safe because the only suite using this stub is serialized.
    nonisolated(unsafe) static var rowCount = 0
    nonisolated(unsafe) static var failingOffset: Int?
    nonisolated(unsafe) static var queries: [[String: String]] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let query = queryItems(request.url!)
        Self.queries.append(query)
        let offset = Int(query["offset"] ?? "") ?? 0
        let rows = (offset..<max(offset, min(offset + 1000, Self.rowCount))).map { index in
            let content = index % 1000 == 0 ? "null" : #""c""#
            return #"{"user_id":"u","date":"\#(index)","content":\#(content),"last_modified":"2026-01-15T08:30:00+00:00","deleted_at":null}"#
        }
        let status = offset == Self.failingOffset ? 400 : 200
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("[\(rows.joined(separator: ","))]".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
