import Foundation
import os
import Supabase

public struct SupabaseSyncRemote: SyncRemote {
    private static let logger = Logger(subsystem: "NoteCal", category: "sync")
    private static let pageSize = 1000

    private let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    public func upsert<Row: Encodable & Sendable>(_ rows: [Row], into table: SyncTable, onConflict: String) async throws {
        try await client.from(table.rawValue).upsert(rows, onConflict: onConflict, returning: .minimal).execute()
    }

    public func setDeletedAt(_ date: Date, in table: SyncTable, match: [String: String]) async throws {
        try await client.from(table.rawValue).update(["deleted_at": date], returning: .minimal).match(match).execute()
    }

    public func fetchChanged<Row: Decodable & Sendable>(
        _: Row.Type, table: SyncTable, since: Date?, userID: String
    ) async throws -> ChangedRows<Row> {
        var rows: [Lossy<Row>] = []
        var page: [Lossy<Row>]
        repeat {
            var query = client.from(table.rawValue).select().eq("user_id", value: userID)
            if let since { query = query.gt("synced_at", value: since) }
            // Newest first: a row edited between pages then shifts others into a repeat, never past a page boundary.
            page = try await query
                .order("synced_at", ascending: false)
                .order(table == .documents ? "date" : "id", ascending: false)
                .range(from: rows.count, to: rows.count + Self.pageSize - 1)
                .execute().value
            rows += page
            // A short page is not the end: the server's row cap may be below pageSize.
        } while !page.isEmpty
        let values = rows.compactMap { row in
            if let error = row.error { Self.logger.error("Skipped a \(table.rawValue) row: \(String(describing: error))") }
            return row.value
        }
        return ChangedRows(rows: values, latest: rows.map(\.syncedAt).max())
    }

    public func fetchGoals(userID: String) async throws -> UserGoalsRow? {
        let rows: [UserGoalsRow] = try await client.from(SyncTable.userGoals.rawValue).select().eq("user_id", value: userID).execute().value
        return rows.first
    }

    public func sessionUserID() async throws -> String { try await client.auth.user().id.uuidString }
}

private struct Lossy<Row: Decodable & Sendable>: Decodable, Sendable {
    private enum CodingKeys: String, CodingKey { case syncedAt = "synced_at" }

    var syncedAt: Date
    var value: Row?
    var error: (any Error)?

    init(from decoder: Decoder) throws {
        syncedAt = try decoder.container(keyedBy: CodingKeys.self).decode(Date.self, forKey: .syncedAt)
        do { value = try Row(from: decoder) } catch { self.error = error }
    }
}
