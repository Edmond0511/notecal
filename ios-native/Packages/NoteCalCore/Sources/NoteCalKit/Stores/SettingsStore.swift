import Foundation
import NoteCalCore
import SwiftData

@MainActor public struct SettingsStore {
    private let services: UserServices
    private let reminders: ReminderScheduler

    public init?(session: AppSession) {
        guard let services = session.services else { return nil }
        (self.services, reminders) = (services, session.reminders)
    }

    public func current() throws -> AppSettings { try AppSettings.load(from: services.defaults) }

    public func setPreferredUnits(_ units: UnitSystem) async throws {
        guard try current().preferredUnits != units else { return }
        try update { $0.preferredUnits = units }
        // The units are a column of the goals row, so without goals there is nothing to push.
        guard try services.container.mainContext.fetchCount(FetchDescriptor<GoalsRecord>()) > 0 else { return }
        try await services.pusher.markDirty(table: .userGoals, id: SyncPusher.goalsID)
    }

    public func setEnterOnlyMode(_ isOn: Bool) throws { try update { $0.enterOnlyMode = isOn } }

    public func setWaterUnit(_ unit: WaterUnits.WaterUnit) throws { try update { $0.waterUnit = unit } }

    public func updateVoiceTip(_ change: (inout VoiceTip) -> Void) throws {
        try update { settings in
            var tip = settings.voiceTip ?? VoiceTip()
            change(&tip)
            settings.voiceTip = tip
        }
    }

    /// Two blank names remove the profile.
    public func setProfile(firstName: String, lastName: String) throws {
        let profile = UserProfile(firstName: Self.trim(firstName), lastName: Self.trim(lastName))
        try update { $0.profile = profile.firstName.isEmpty && profile.lastName.isEmpty ? nil : profile }
    }

    /// Returns whether notifications are on now: false after `true` means the user denied permission.
    @discardableResult public func setNotificationsEnabled(_ isOn: Bool) async throws -> Bool {
        if isOn, await !reminders.requestPermission() { return false }
        try await updateReminders { $0.notificationsEnabled = isOn }
        return isOn
    }

    public func toggleReminder(id: String) async throws { try await updateReminder(id) { $0.enabled.toggle() } }

    /// `time` is "HH:mm", 24 hour.
    public func setReminderTime(id: String, time: String) async throws { try await updateReminder(id) { $0.time = time } }

    /// Ignores a blank name.
    public func addReminder(name: String, time: String) async throws {
        let name = Self.trim(name)
        guard !name.isEmpty else { return }
        let reminder = MealReminder(id: RecordIDs.shared.next(), name: name, time: time, enabled: true, isDefault: false)
        try await updateReminders { $0.mealReminders.append(reminder) }
    }

    /// The default reminders can only be switched off.
    public func deleteReminder(id: String) async throws {
        try await updateReminders { $0.mealReminders.removeAll { $0.id == id && !$0.isDefault } }
    }

    private func updateReminder(_ id: String, _ change: (inout MealReminder) -> Void) async throws {
        try await updateReminders { settings in
            for index in settings.mealReminders.indices where settings.mealReminders[index].id == id {
                change(&settings.mealReminders[index])
            }
        }
    }

    private func updateReminders(_ change: (inout AppSettings) -> Void) async throws {
        let settings = try update(change)
        try await reminders.apply(reminders: settings.mealReminders, enabled: settings.notificationsEnabled)
    }

    @discardableResult private func update(_ change: (inout AppSettings) -> Void) throws -> AppSettings {
        var settings = try current()
        change(&settings)
        try settings.save(to: services.defaults)
        return settings
    }

    private static func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
