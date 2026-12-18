import Foundation
import Testing
@testable import NoteCalKit

@Suite final class PersistenceSettingsTests {
    private let suite = "PersistenceSettingsTests-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: suite)) }
    deinit { defaults.removePersistentDomain(forName: suite) }

    @Test func appSettingsDefaultsMatchRN() throws {
        let settings = try AppSettings.load(from: defaults)
        #expect(settings.preferredUnits == .metric && settings.entryMode == .freeform)
        #expect(!settings.enterOnlyMode && !settings.notificationsEnabled && !settings.pendingPaywallAfterAuth)
        #expect(settings.mealReminders.map { "\($0.id) \($0.name) \($0.time) \($0.enabled) \($0.isDefault)" }
            == ["breakfast Breakfast 08:00 true true", "lunch Lunch 12:00 true true", "dinner Dinner 18:00 true true"])
        #expect(settings.profile == nil && settings.recentlyLoggedClearedAt == nil)
    }

    @Test func appSettingsRoundTrip() throws {
        var settings = AppSettings()
        (settings.preferredUnits, settings.entryMode) = (.imperial, .dash)
        (settings.enterOnlyMode, settings.notificationsEnabled, settings.pendingPaywallAfterAuth) = (true, true, true)
        settings.mealReminders = [MealReminder(id: "1", name: "Snack", time: "15:30", enabled: false, isDefault: false)]
        (settings.profile, settings.recentlyLoggedClearedAt) = (UserProfile(firstName: "A", lastName: "B"), Date(timeIntervalSince1970: 1_768_465_800))
        try settings.save(to: defaults)
        #expect(try AppSettings.load(from: defaults) == settings)
    }

    @Test func syncStateRoundTrip() throws {
        #expect(try SyncState.load(from: defaults) == SyncState())
        var state = SyncState()
        (state.dirty.documents, state.dirty.user_goals) = (["20260115"], ["current"])
        (state.lastPull, state.lastSignedInUserID) = (Date(timeIntervalSince1970: 1_768_465_800), "user")
        try state.save(to: defaults)
        #expect(try SyncState.load(from: defaults) == state)
    }

    @Test func dirtySetMatchesRNIncludingOldDataWithoutGoals() throws {
        let json = try JSONSerialization.jsonObject(with: NoteCalJSON.encoder.encode(DirtySet())) as? [String: [String]]
        #expect(json == ["food_entries": [], "documents": [], "saved_entries": [], "custom_meals": [], "weight_entries": [], "user_goals": []])
        let dirty = try NoteCalJSON.decoder.decode(DirtySet.self, from: Data(#"{"food_entries":["1"],"documents":["20260115"]}"#.utf8))
        #expect(dirty.food_entries == ["1"] && dirty.documents == ["20260115"] && dirty.user_goals.isEmpty)
    }
}
