import Foundation

/// Same JSON shape as RN `sync-dirty`. `documents` holds day keys; `user_goals` holds the sentinel "current".
public struct DirtySet: Codable, Equatable, Sendable {
    public var food_entries: [String] = []
    public var documents: [String] = []
    public var saved_entries: [String] = []
    public var custom_meals: [String] = []
    public var weight_entries: [String] = []
    public var user_goals: [String] = []

    public init() {}

    /// Older RN data may lack keys such as `user_goals`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func ids(_ key: CodingKeys) throws -> [String] { try container.decodeIfPresent([String].self, forKey: key) ?? [] }
        (food_entries, documents, saved_entries) = (try ids(.food_entries), try ids(.documents), try ids(.saved_entries))
        (custom_meals, weight_entries, user_goals) = (try ids(.custom_meals), try ids(.weight_entries), try ids(.user_goals))
    }
}

public struct SyncState: Codable, Equatable, Sendable {
    static let key = "sync-state"

    public var dirty = DirtySet()
    public var lastPull: Date?
    public var lastSignedInUserID: String?
    /// Deletes the server has not confirmed.
    public var deleted = DirtySet()
    /// The newest `synced_at` pulled, by table name.
    public var cursors: [String: Date] = [:]

    public init() {}

    /// State saved by older versions lacks `deleted` and `cursors`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dirty = try container.decode(DirtySet.self, forKey: .dirty)
        lastPull = try container.decodeIfPresent(Date.self, forKey: .lastPull)
        lastSignedInUserID = try container.decodeIfPresent(String.self, forKey: .lastSignedInUserID)
        deleted = try container.decodeIfPresent(DirtySet.self, forKey: .deleted) ?? DirtySet()
        cursors = try container.decodeIfPresent([String: Date].self, forKey: .cursors) ?? [:]
    }

    public static func load(from defaults: UserDefaults = .standard) throws -> SyncState {
        guard let data = defaults.data(forKey: key) else { return SyncState() }
        return try NoteCalJSON.decoder.decode(SyncState.self, from: data)
    }

    public func save(to defaults: UserDefaults = .standard) throws {
        defaults.set(try NoteCalJSON.encoder.encode(self), forKey: Self.key)
    }
}
