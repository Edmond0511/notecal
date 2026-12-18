import Foundation

enum HealthTable: String, Sendable { case food_entries, weight_entries }

/// Same JSON shape as RN `health-dirty` and `health-dirty-deletes`.
struct HealthDirtySet: Codable, Equatable, Sendable {
    var food_entries: [String] = []
    var weight_entries: [String] = []

    subscript(table: HealthTable) -> [String] {
        get { table == .food_entries ? food_entries : weight_entries }
        set { if table == .food_entries { food_entries = newValue } else { weight_entries = newValue } }
    }
}

struct HealthDirtyState: Equatable, Sendable {
    var writes = HealthDirtySet()
    var deletes = HealthDirtySet()
    var failures: [String: Int] = [:]
}

struct HealthDirtyStore {
    static let writesKey = "health-dirty"
    static let deletesKey = "health-dirty-deletes"
    static let failuresKey = "health-failure-counts"

    let defaults: UserDefaults

    func load() throws -> HealthDirtyState {
        try HealthDirtyState(writes: read(Self.writesKey) ?? HealthDirtySet(), deletes: read(Self.deletesKey) ?? HealthDirtySet(),
                             failures: read(Self.failuresKey) ?? [:])
    }

    func update(_ change: (inout HealthDirtyState) -> Void) throws {
        var state = try load()
        change(&state)
        let encoder = NoteCalJSON.encoder
        let (writes, deletes, failures) = try (encoder.encode(state.writes), encoder.encode(state.deletes), encoder.encode(state.failures))
        defaults.set(writes, forKey: Self.writesKey)
        defaults.set(deletes, forKey: Self.deletesKey)
        defaults.set(failures, forKey: Self.failuresKey)
    }

    private func read<T: Decodable>(_ key: String) throws -> T? {
        try defaults.data(forKey: key).map { try NoteCalJSON.decoder.decode(T.self, from: $0) }
    }
}
