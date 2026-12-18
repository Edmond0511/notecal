import Foundation
import MMKV

/// RN keys outside the Zustand store. Values the Swift app already wrote win, since it may have run before this import.
struct RNExtras {
    private struct Settings: Decodable {
        var healthEnabled, pushNutritionEnabled, weightSyncEnabled, healthAuthRevoked, defaultSourceHintDismissed: Bool?
        var lastHealthPull: Double?
    }

    private let freeCalls: [String: Double]
    private let writes, deletes, failures, settings: String?

    init(_ mmkv: MMKV) {
        let keys = mmkv.allKeys().compactMap { $0 as? String }.filter { $0.hasPrefix("free-ai-calls:") }
        freeCalls = Dictionary(uniqueKeysWithValues: keys.map { ($0, mmkv.double(forKey: $0)) })
        writes = mmkv.string(forKey: "health-dirty")
        deletes = mmkv.string(forKey: "health-dirty-deletes")
        failures = mmkv.string(forKey: "health-failure-counts")
        settings = mmkv.string(forKey: "health-settings")
    }

    func save(to defaults: UserDefaults, state: inout RNState) {
        for (key, value) in freeCalls {
            guard let count = Int(exactly: value) else { state.skip("free-ai-calls", "not a whole number"); continue }
            defaults.set(max(count, defaults.integer(forKey: key)), forKey: key)
        }
        do { try saveDirty(to: defaults, state: &state) } catch { state.skip("health-dirty", "\(error)") }
        do { try saveSettings(to: defaults, state: &state) } catch { state.skip("health-settings", "\(error)") }
    }

    private func saveDirty(to defaults: UserDefaults, state: inout RNState) throws {
        let writes = state.decode([String: [String]].self, json: writes, "health-dirty") ?? [:]
        let deletes = state.decode([String: [String]].self, json: deletes, "health-dirty-deletes") ?? [:]
        let failures = state.decode([String: Int].self, json: failures, "health-failure-counts") ?? [:]
        try HealthDirtyStore(defaults: defaults).update { dirty in
            for table in [HealthTable.food_entries, .weight_entries] {
                let known = Set(dirty.writes[table] + dirty.deletes[table])
                dirty.writes[table] += (writes[table.rawValue] ?? []).filter { !known.contains($0) }
                dirty.deletes[table] += (deletes[table.rawValue] ?? []).filter { !known.contains($0) }
            }
            dirty.failures.merge(failures) { current, _ in current }
        }
    }

    private func saveSettings(to defaults: UserDefaults, state: inout RNState) throws {
        guard defaults.data(forKey: HealthSettings.key) == nil,
              let rn = state.decode(Settings.self, json: settings, "health-settings") else { return }
        var settings = HealthSettings()
        settings.healthEnabled = rn.healthEnabled ?? settings.healthEnabled
        settings.pushNutritionEnabled = rn.pushNutritionEnabled ?? settings.pushNutritionEnabled
        settings.weightSyncEnabled = rn.weightSyncEnabled ?? settings.weightSyncEnabled
        settings.healthAuthRevoked = rn.healthAuthRevoked ?? settings.healthAuthRevoked
        settings.defaultSourceHintDismissed = rn.defaultSourceHintDismissed ?? settings.defaultSourceHintDismissed
        settings.lastHealthPull = rn.lastHealthPull.map { Date(timeIntervalSince1970: $0 / 1000) }
        try settings.save(to: defaults)
    }
}
