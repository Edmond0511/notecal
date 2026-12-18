import Foundation

public struct HealthSettings: Codable, Equatable, Sendable {
    static let key = "health-settings"

    public var healthEnabled = false
    public var pushNutritionEnabled = true
    public var weightSyncEnabled = true
    public var healthAuthRevoked = false
    /// RN stores this as epoch milliseconds.
    public var lastHealthPull: Date?
    public var defaultSourceHintDismissed = false

    public init() {}

    public static func load(from defaults: UserDefaults = .standard) throws -> HealthSettings {
        guard let data = defaults.data(forKey: key) else { return HealthSettings() }
        return try NoteCalJSON.decoder.decode(HealthSettings.self, from: data)
    }

    public func save(to defaults: UserDefaults = .standard) throws {
        defaults.set(try NoteCalJSON.encoder.encode(self), forKey: Self.key)
    }
}
