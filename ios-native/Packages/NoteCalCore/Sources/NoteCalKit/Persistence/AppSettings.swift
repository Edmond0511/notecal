import Foundation
import NoteCalCore

public struct AppSettings: Codable, Equatable, Sendable {
    static let key = "app-settings"

    public var preferredUnits = UnitSystem.metric
    public var enterOnlyMode = false
    public var notificationsEnabled = false
    public var mealReminders = [
        MealReminder(id: "breakfast", name: "Breakfast", time: "08:00", enabled: true, isDefault: true),
        MealReminder(id: "lunch", name: "Lunch", time: "12:00", enabled: true, isDefault: true),
        MealReminder(id: "dinner", name: "Dinner", time: "18:00", enabled: true, isDefault: true),
    ]
    public var pendingPaywallAfterAuth = false
    public var profile: UserProfile?
    public var recentlyLoggedClearedAt: Date?
    public var waterUnit: WaterUnits.WaterUnit?
    public var weekStart: WeekStart?

    public init() {}

    public static func load(from defaults: UserDefaults = .standard) throws -> AppSettings {
        guard let data = defaults.data(forKey: key) else { return AppSettings() }
        return try NoteCalJSON.decoder.decode(AppSettings.self, from: data)
    }

    public func save(to defaults: UserDefaults = .standard) throws {
        defaults.set(try NoteCalJSON.encoder.encode(self), forKey: Self.key)
    }
}
