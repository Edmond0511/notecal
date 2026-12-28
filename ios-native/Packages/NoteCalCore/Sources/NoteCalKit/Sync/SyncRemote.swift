import Foundation
import NoteCalCore

public enum SyncTable: String, CaseIterable, Sendable {
    case foodEntries = "food_entries", documents, savedEntries = "saved_entries"
    case customMeals = "custom_meals", weightEntries = "weight_entries", userGoals = "user_goals"

    var onConflict: String {
        switch self {
        case .documents: "user_id,date"
        case .userGoals: "user_id"
        default: "id"
        }
    }
}

public struct ChangedRows<Row: Sendable>: Sendable {
    public var rows: [Row] = []
    /// The newest `synced_at` among them, including rows that were skipped.
    public var latest: Date?

    public init(rows: [Row] = [], latest: Date? = nil) { (self.rows, self.latest) = (rows, latest) }
}

extension DirtySet {
    public subscript(table: SyncTable) -> [String] {
        get { self[keyPath: Self.keyPath(table)] }
        set { self[keyPath: Self.keyPath(table)] = newValue }
    }

    mutating func insert(_ ids: [String], in table: SyncTable) {
        let known = Set(self[table])
        self[table] += ids.filter { !known.contains($0) }
    }

    private static func keyPath(_ table: SyncTable) -> WritableKeyPath<DirtySet, [String]> {
        switch table {
        case .foodEntries: \.food_entries
        case .documents: \.documents
        case .savedEntries: \.saved_entries
        case .customMeals: \.custom_meals
        case .weightEntries: \.weight_entries
        case .userGoals: \.user_goals
        }
    }
}

public protocol SyncRemote: Sendable {
    func upsert<Row: Encodable & Sendable>(_ rows: [Row], into table: SyncTable, onConflict: String) async throws
    /// Updates the rows whose columns equal every value in `match`.
    func setDeletedAt(_ date: Date, in table: SyncTable, match: [String: String]) async throws
    /// The user's rows whose server-set `synced_at` is after `since` (all when nil). Rows that cannot be decoded are skipped.
    func fetchChanged<Row: Decodable & Sendable>(
        _ type: Row.Type, table: SyncTable, since: Date?, userID: String
    ) async throws -> ChangedRows<Row>
    /// Never filtered by time, so nil means the row does not exist.
    func fetchGoals(userID: String) async throws -> UserGoalsRow?
    func sessionUserID() async throws -> String
}

/// RN syncSubscriber's rules for which edits need a push. New records always do.
public enum SyncChange {
    public static func needsPush(from old: Entry, to new: Entry) -> Bool { old.updatedAt != new.updatedAt }

    public static func needsPush(from old: Document, to new: Document) -> Bool { old.lastModified != new.lastModified }

    public static func needsPush(from old: SavedEntry, to new: SavedEntry) -> Bool {
        old.lastUsedAt != new.lastUsedAt || old.usageCount != new.usageCount
    }

    public static func needsPush(from old: CustomMeal, to new: CustomMeal) -> Bool {
        old.updatedAt != new.updatedAt || old.usageCount != new.usageCount
    }

    /// Ignores the local-only `source` and `healthSampleId`.
    public static func needsPush(from old: WeightEntry, to new: WeightEntry) -> Bool {
        old.weightKg != new.weightKg || old.date != new.date || old.note != new.note
            || old.photoUri != new.photoUri || old.photoUris != new.photoUris
    }
}
