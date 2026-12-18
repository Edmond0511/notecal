import Foundation
import Supabase

public struct SupabaseSyncRemote: SyncRemote {
    private let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    public func upsert<Row: Encodable & Sendable>(_ rows: [Row], into table: SyncTable, onConflict: String) async throws {
        try await client.from(table.rawValue).upsert(rows, onConflict: onConflict, returning: .minimal).execute()
    }

    public func setDeletedAt(_ date: Date, in table: SyncTable, match: [String: String]) async throws {
        try await client.from(table.rawValue).update(["deleted_at": date], returning: .minimal).match(match).execute()
    }
}
