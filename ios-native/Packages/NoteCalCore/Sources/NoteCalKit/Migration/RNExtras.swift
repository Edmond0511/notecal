import Foundation
import MMKV
import NoteCalCore

/// RN keys outside the Zustand store. Values the Swift app already wrote win, since it may have run before this import.
struct RNExtras {
    private struct Settings: Decodable {
        var healthEnabled, pushNutritionEnabled, weightSyncEnabled, healthAuthRevoked, defaultSourceHintDismissed: Bool?
        var lastHealthPull: Double?
    }

    private let freeCalls: [String: Double]
    private let writes, deletes, failures, settings, photoQueue, photoCacheMap: String?

    init(_ mmkv: MMKV) {
        let keys = mmkv.allKeys().compactMap { $0 as? String }.filter { $0.hasPrefix("free-ai-calls:") }
        freeCalls = Dictionary(uniqueKeysWithValues: keys.map { ($0, mmkv.double(forKey: $0)) })
        writes = mmkv.string(forKey: "health-dirty")
        deletes = mmkv.string(forKey: "health-dirty-deletes")
        failures = mmkv.string(forKey: "health-failure-counts")
        settings = mmkv.string(forKey: "health-settings")
        photoQueue = mmkv.string(forKey: "photo-upload-queue")
        photoCacheMap = mmkv.string(forKey: "photo-cache-map")
    }

    func save(to defaults: UserDefaults, state: inout RNState) {
        for (key, value) in freeCalls {
            guard let count = Int(exactly: value) else { state.skip("free-ai-calls", "not a whole number"); continue }
            defaults.set(max(count, defaults.integer(forKey: key)), forKey: key)
        }
        do { try saveDirty(to: defaults, state: &state) } catch { state.skip("health-dirty", "\(error)") }
        do { try saveSettings(to: defaults, state: &state) } catch { state.skip("health-settings", "\(error)") }
        do { try savePhotoQueue(to: defaults, state: &state) } catch { state.skip("photo-upload-queue", "\(error)") }
        do { try savePhotoCacheMap(to: defaults, state: &state) } catch { state.skip("photo-cache-map", "\(error)") }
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

    private func savePhotoQueue(to defaults: UserDefaults, state: inout RNState) throws {
        guard let photoQueue else { return }
        guard let items = try JSONSerialization.jsonObject(with: Data(photoQueue.utf8)) as? [Any] else {
            state.skip("photo-upload-queue", "not an array")
            return
        }
        var queue = try defaults.data(forKey: PhotoSyncService.queueKey).map { try NoteCalJSON.decoder.decode([PhotoUpload].self, from: $0) } ?? []
        for item in items {
            guard let upload = state.decode(PhotoUpload.self, item, "photo-upload-queue") else { continue }
            if !queue.contains(where: { $0.entryId == upload.entryId && $0.photoIndex == upload.photoIndex }) { queue.append(upload) }
        }
        defaults.set(try NoteCalJSON.encoder.encode(queue), forKey: PhotoSyncService.queueKey)
    }

    private func savePhotoCacheMap(to defaults: UserDefaults, state: inout RNState) throws {
        guard let rn = state.decode([String: String].self, json: photoCacheMap, "photo-cache-map") else { return }
        let current = try defaults.data(forKey: PhotoSyncService.cacheMapKey).map { try NoteCalJSON.decoder.decode([String: String].self, from: $0) } ?? [:]
        defaults.set(try NoteCalJSON.encoder.encode(current.merging(rn) { current, _ in current }), forKey: PhotoSyncService.cacheMapKey)
    }
}
