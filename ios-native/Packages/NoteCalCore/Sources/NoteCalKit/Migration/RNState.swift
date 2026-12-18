import Foundation
import NoteCalCore
import os

/// Decodes the persisted Zustand store value by value, so one bad value cannot fail the import.
struct RNState {
    private static let logger = Logger(subsystem: "NoteCal", category: "migration")

    private var state: [String: Any] = [:]
    private(set) var skipped = 0

    init() {}

    init(storage: String) throws {
        guard let envelope = try? JSONSerialization.jsonObject(with: Data(storage.utf8)) as? [String: Any],
              let state = envelope["state"] as? [String: Any] else { throw MMKVImportError.unreadableStore }
        self.state = state
        // Versions below 8 only added defaults, which decoding already applies to missing keys.
        if let version = envelope["version"] as? Double, version < 9 { migrateWaterToMl() }
    }

    mutating func value<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        decode(type, state[key], key)
    }

    mutating func list<T: Decodable>(_ type: T.Type, _ key: String) -> [T]? {
        elements(key).map { $0.compactMap { decode(type, $0, key) } }
    }

    mutating func list<T: Decodable, Item: Decodable>(_ type: T.Type, _ key: String, itemsOf item: Item.Type) -> [T]? {
        elements(key).map { owners in
            owners.compactMap { owner in
                guard var owner = owner as? [String: Any] else { return decode(type, owner, key) }
                let items = (owner["items"] as? [Any] ?? []).map(Self.withItemDefaults)
                owner["items"] = items.filter { decode(item, $0, "\(key).items") != nil }
                return decode(type, owner, key)
            }
        }
    }

    mutating func decode<T: Decodable>(_ type: T.Type, _ value: Any?, _ label: String) -> T? {
        guard let value, !(value is NSNull) else { return nil }
        do {
            // Wrapped because decodeLenient parses a bare string as JSON text.
            return try NoteCalJSON.decodeLenient([T].self, from: [value])?.first
        } catch {
            skip(label, "\(error)")
            return nil
        }
    }

    mutating func decode<T: Decodable>(_ type: T.Type, json: String?, _ label: String) -> T? {
        guard let json else { return nil }
        return decode(type, (try? JSONSerialization.jsonObject(with: Data(json.utf8))) ?? json, label)
    }

    mutating func skip(_ label: String, _ reason: String) {
        skipped += 1
        Self.logger.error("Skipped \(label, privacy: .public): \(reason)")
    }

    private mutating func elements(_ key: String) -> [Any]? {
        guard let value = state[key], !(value is NSNull) else { return nil }
        if let elements = value as? [Any] { return elements }
        skip(key, "not an array")
        return nil
    }

    /// Items saved by early RN builds lack fields the Swift model requires.
    private static func withItemDefaults(_ item: Any) -> Any {
        guard var item = item as? [String: Any] else { return item }
        if item["citations"] as? [Any] == nil { item["citations"] = [Any]() }
        if var reasoning = item["reasoning"] as? [String: Any], reasoning["assumptions"] as? [Any] == nil {
            reasoning["assumptions"] = [Any]()
            item["reasoning"] = reasoning
        }
        return item
    }

    /// RN's v9 migration. Like RN, it leaves water in saved entries alone.
    private mutating func migrateWaterToMl() {
        func toMl(_ liters: Double) -> Double { NumberFormat.jsRound(liters * 1000) }

        if let entries = state["entries"] as? [Any] {
            state["entries"] = entries.map { entry -> Any in
                guard var entry = entry as? [String: Any], let items = entry["items"] as? [Any] else { return entry }
                entry["items"] = items.map { item -> Any in
                    guard var item = item as? [String: Any], item["sourceId"] as? String == "water",
                          var macros = item["macros"] as? [String: Any], let liters = macros["water"] as? Double else { return item }
                    macros["water"] = toMl(liters)
                    (item["macros"], item["qty"]) = (macros, toMl(liters))
                    if item["unit"] as? String == "L" { item["unit"] = "mL" }
                    return item
                }
                return entry
            }
        }
        if var goals = state["goals"] as? [String: Any], var targets = goals["manualTargets"] as? [String: Any],
           let liters = targets["water"] as? Double {
            targets["water"] = toMl(liters)
            goals["manualTargets"] = targets
            state["goals"] = goals
        }
    }
}
