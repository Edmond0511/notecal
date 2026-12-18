import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

extension NutritionAPITests {
    struct SyncPullRemoteTests {
        private func query() throws -> [String: String] {
            let url = try #require(StubURLProtocol.lastRequest?.url)
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        }

        @Test(arguments: [
            (.foodEntries, "updated_at"), (.customMeals, "updated_at"), (.weightEntries, "updated_at"),
            (.documents, "last_modified"), (.savedEntries, "last_used_at"),
        ] as [(SyncTable, String)])
        func incrementalFetchFiltersOnTheChangedColumn(table: SyncTable, column: String) async throws {
            let remote = SupabaseSyncRemote(client: stubClient(.http(200, "[]")))
            _ = try await remote.fetchChanged(DocumentRow.self, table: table, since: Date(timeIntervalSince1970: 1_768_465_800), userID: "u")
            #expect(StubURLProtocol.lastRequest?.url?.path() == "/rest/v1/\(table.rawValue)")
            #expect(try query() == ["select": "*", "user_id": "eq.u", column: "gt.2026-01-15T08:30:00.000Z", "order": "\(column).asc.nullslast"])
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
