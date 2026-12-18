import Foundation
import Testing
@testable import NoteCalKit

@Suite final class HealthClientSettingsTests {
    private let suite = "HealthClientSettingsTests-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: suite)) }
    deinit { defaults.removePersistentDomain(forName: suite) }

    @Test func defaultsMatchRN() throws {
        let settings = try HealthSettings.load(from: defaults)
        #expect(!settings.healthEnabled && settings.pushNutritionEnabled && settings.weightSyncEnabled)
        #expect(!settings.healthAuthRevoked && settings.lastHealthPull == nil && !settings.defaultSourceHintDismissed)
    }

    @Test func roundTrip() throws {
        var settings = HealthSettings()
        (settings.healthEnabled, settings.pushNutritionEnabled, settings.weightSyncEnabled) = (true, false, false)
        (settings.healthAuthRevoked, settings.defaultSourceHintDismissed) = (true, true)
        settings.lastHealthPull = Date(timeIntervalSince1970: 1_768_465_800)
        try settings.save(to: defaults)
        #expect(try HealthSettings.load(from: defaults) == settings)
    }
}
