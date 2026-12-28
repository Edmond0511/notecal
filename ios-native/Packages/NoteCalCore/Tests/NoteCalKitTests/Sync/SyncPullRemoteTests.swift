import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

extension NutritionAPITests {
    struct SyncPullRemoteTests {
        private func query() throws -> [String: String] {
            queryItems(try #require(StubURLProtocol.lastRequest?.url))
        }

        private func pagedRemote(_ rows: [String], serverCap: Int = 1000, failingOffset: Int? = nil) -> SupabaseSyncRemote {
            (PagedURLProtocol.rows, PagedURLProtocol.serverCap) = (rows, serverCap)
            (PagedURLProtocol.failingOffset, PagedURLProtocol.queries) = (failingOffset, [])
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [PagedURLProtocol.self]
            let config = NoteCalConfig(supabaseURL: URL(string: "https://stub.supabase.co")!, supabaseAnonKey: "anon",
                                       revenueCatKey: "", googleIOSClientID: "", googleWebClientID: "")
            return SupabaseSyncRemote(client: SupabaseProvider.makeClient(config: config, session: URLSession(configuration: configuration)))
        }

        @Test(arguments: [
            (.foodEntries, "id"), (.customMeals, "id"), (.weightEntries, "id"), (.savedEntries, "id"), (.documents, "date"),
        ] as [(SyncTable, String)])
        func incrementalFetchFiltersOnTheServerTimestamp(table: SyncTable, key: String) async throws {
            let remote = SupabaseSyncRemote(client: stubClient(.http(200, "[]")))
            _ = try await remote.fetchChanged(DocumentRow.self, table: table, since: Date(timeIntervalSince1970: 1_768_465_800), userID: "u")
            #expect(StubURLProtocol.lastRequest?.url?.path() == "/rest/v1/\(table.rawValue)")
            #expect(try query() == [
                "select": "*", "user_id": "eq.u", "synced_at": "gt.2026-01-15T08:30:00.000Z",
                "order": "synced_at.desc.nullslast,\(key).desc.nullslast", "offset": "0", "limit": "1000",
            ])
        }

        private func documentRows(_ count: Int) -> [String] {
            (0..<count).map { index in
                let content = index % 1000 == 0 ? "null" : #""c""#
                return #"{"user_id":"u","date":"\#(index)","content":\#(content),"last_modified":"2026-01-15T08:30:00+00:00","#
                    + #""synced_at":"2026-01-15T08:30:00+00:00","deleted_at":null}"#
            }
        }

        // Undecodable rows (every 1000th) must still advance the offset.
        @Test(arguments: [
            (2500, 1000, ["0", "1000", "2000", "2500"]), (2000, 1000, ["0", "1000", "2000"]),
            (2500, 600, ["0", "600", "1200", "1800", "2400", "2500"]), (0, 1000, ["0"]),
        ])
        func fetchesPagesUntilAnEmptyOne(rowCount: Int, serverCap: Int, offsets: [String]) async throws {
            let remote = pagedRemote(documentRows(rowCount), serverCap: serverCap)
            let rows = try await remote.fetchChanged(
                DocumentRow.self, table: .documents, since: Date(timeIntervalSince1970: 1_768_465_800), userID: "u")
            #expect(rows.rows.map(\.date) == (0..<rowCount).filter { $0 % 1000 != 0 }.map(String.init))
            #expect(PagedURLProtocol.queries == offsets.map {
                ["select": "*", "user_id": "eq.u", "synced_at": "gt.2026-01-15T08:30:00.000Z",
                 "order": "synced_at.desc.nullslast,date.desc.nullslast", "offset": $0, "limit": "1000"]
            })
        }

        @Test func errorMidPagingThrows() async {
            let remote = pagedRemote(documentRows(2500), failingOffset: 1000)
            await #expect(throws: (any Error).self) {
                try await remote.fetchChanged(DocumentRow.self, table: .documents, since: nil, userID: "u")
            }
            #expect(PagedURLProtocol.queries.map { $0["offset"] } == ["0", "1000"])
        }

        @Test func firstFetchHasNoFilterAndSkippedRowsStillCountAsSeen() async throws {
            let rows = #"""
            {"user_id":"u","date":"20260115","content":null,"last_modified":"2026-01-15T08:30:00+00:00","synced_at":"2026-01-15T09:00:00+00:00","deleted_at":null}
            {"user_id":"u","date":"20260116","content":"a","last_modified":"2026-01-15T08:30:00+00:00","synced_at":"2026-01-15T08:30:00+00:00","deleted_at":null}
            {"user_id":"u","date":"20260117","content":"b","last_modified":"2026-01-15T08:30:00.12+00:00","synced_at":"2026-01-15T08:30:00.12+00:00","deleted_at":null}
            {"user_id":"u","date":"20260118","content":"c","last_modified":"2026-01-15T08:30:00.123456+00:00","synced_at":"2026-01-15T08:30:00.123456+00:00","deleted_at":null}
            """#.components(separatedBy: "\n")
            let fetched = try await pagedRemote(rows).fetchChanged(DocumentRow.self, table: .documents, since: nil, userID: "u")
            #expect(fetched.rows.map(\.content) == ["a", "b", "c"])
            #expect(fetched.latest == Date(timeIntervalSince1970: 1_768_467_600))
            #expect(PagedURLProtocol.queries.allSatisfy { $0["synced_at"] == nil })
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
    nonisolated(unsafe) static var rows: [String] = []
    nonisolated(unsafe) static var serverCap = 1000
    nonisolated(unsafe) static var failingOffset: Int?
    nonisolated(unsafe) static var queries: [[String: String]] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let query = queryItems(request.url!)
        Self.queries.append(query)
        let offset = Int(query["offset"] ?? "") ?? 0
        let limit = min(Int(query["limit"] ?? "") ?? .max, Self.serverCap)
        let rows = Self.rows.dropFirst(offset).prefix(limit)
        let status = offset == Self.failingOffset ? 400 : 200
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("[\(rows.joined(separator: ","))]".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
