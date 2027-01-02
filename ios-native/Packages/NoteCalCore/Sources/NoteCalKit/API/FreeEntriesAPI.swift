import NoteCalCore
import Supabase

struct FreeEntriesAPI: Sendable {
    private struct Row: Decodable {
        var used: Int
        var entry_limit: Int
    }

    let client: SupabaseClient

    func status() async throws -> FreeEntries? {
        let rows: [Row] = try await client.rpc("free_entries_status").execute().value
        return rows.first.map { FreeEntries(used: $0.used, limit: $0.entry_limit) }
    }
}
