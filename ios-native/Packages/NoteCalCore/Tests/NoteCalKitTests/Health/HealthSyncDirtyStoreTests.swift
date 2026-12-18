import Foundation
import Testing
@testable import NoteCalKit

@Suite final class HealthSyncDirtyStoreTests {
    private let suite = "HealthSyncDirtyStoreTests-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: suite)) }
    deinit { defaults.removePersistentDomain(forName: suite) }

    @Test func readsAndWritesRNJSON() throws {
        let json = [
            "health-dirty": #"{"food_entries":["1"],"weight_entries":[]}"#,
            "health-dirty-deletes": #"{"food_entries":[],"weight_entries":["2"]}"#,
            "health-failure-counts": #"{"1":3}"#,
        ]
        json.forEach { defaults.set(Data($1.utf8), forKey: $0) }
        let store = HealthDirtyStore(defaults: defaults)
        #expect(try store.load() == HealthDirtyState(writes: HealthDirtySet(food_entries: ["1"]), deletes: HealthDirtySet(weight_entries: ["2"]),
                                                     failures: ["1": 3]))
        try store.update { $0.writes[.weight_entries] = ["3"] }
        let written = try JSONSerialization.jsonObject(with: #require(defaults.data(forKey: "health-dirty"))) as? [String: [String]]
        #expect(written == ["food_entries": ["1"], "weight_entries": ["3"]])
    }

    @Test func emptyByDefault() throws {
        #expect(try HealthDirtyStore(defaults: defaults).load() == HealthDirtyState())
    }
}
