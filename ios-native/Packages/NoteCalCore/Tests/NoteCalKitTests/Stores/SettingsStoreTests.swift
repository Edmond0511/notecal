import Foundation
import NoteCalCore
import Testing
import UserNotifications
@testable import NoteCalKit

@MainActor private final class FakeCenter: NotificationCenterClient {
    var isAllowed = true
    var times: [String: String] = [:]

    func requestAuthorization() async throws -> Bool { isAllowed }
    func add(_ request: UNNotificationRequest) async throws {
        let time = (request.trigger as? UNCalendarNotificationTrigger)?.dateComponents
        times[request.identifier] = "\(time?.hour ?? -1):\(time?.minute ?? -1)"
    }
    func removePending(identifiers: [String]) { identifiers.forEach { times[$0] = nil } }
    func removeAllPending() { times = [:] }
}

@MainActor @Suite(.stopsSessions) struct SettingsStoreTests {
    private let center = FakeCenter()

    private func launch(_ fixture: AppSessionFixture) async throws -> AppSession {
        var dependencies = fixture.makeDependencies()
        dependencies.reminders = ReminderScheduler(center: center)
        fixture.auth.currentUser = AppSessionFixture.user(userA)
        let session = AppSession(dependencies: dependencies)
        StopsSessions.Sessions.current?.launched.append(session)
        try await session.launch()
        return session
    }

    private func store(_ fixture: AppSessionFixture) async throws -> SettingsStore {
        try #require(SettingsStore(session: try await launch(fixture)))
    }

    @Test func needsALaunchedSession() async {
        #expect(SettingsStore(session: await AppSessionFixture().makeSession()) == nil)
    }

    @Test func preferencesAreSavedForTheUser() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try store.setEnterOnlyMode(true)
        try store.setWaterUnit(.oz)
        try store.updateVoiceTip { $0.usedVoiceFromMenu = true }
        try store.updateVoiceTip { $0.isDone = true }
        try store.setProfile(firstName: " Sam ", lastName: "")
        let saved = try AppSettings.load(from: fixture.stores.defaults(for: userA))
        #expect(saved.enterOnlyMode)
        #expect(saved.waterUnit == .oz)
        #expect(saved.voiceTip?.usedVoiceFromMenu == true && saved.voiceTip?.isDone == true)
        #expect(saved.profile == UserProfile(firstName: "Sam", lastName: ""))
        #expect(try store.current() == saved)
        try store.setProfile(firstName: " ", lastName: "")
        #expect(try store.current().profile == nil)
    }

    @Test func unitsSyncWithTheGoalsRow() async throws {
        let fixture = await AppSessionFixture(), session = try await launch(fixture)
        let store = try #require(SettingsStore(session: session)), goals = try #require(GoalsStore(session: session))
        // A failing push keeps the dirty mark, however long the test takes.
        await fixture.remote.fail(with: URLError(.notConnectedToInternet))
        func dirty() throws -> [String] { try fixture.state(userA).dirty.user_goals }

        try await store.setPreferredUnits(.imperial)
        #expect(try store.current().preferredUnits == .imperial)
        #expect(try dirty().isEmpty)

        try await goals.setManualTargets(ManualTargets(kcal: 2000))
        await session.services?.pusher.cancelPending()
        try await session.services?.pusher.updateState { @Sendable in $0.dirty.user_goals = [] }
        try await store.setPreferredUnits(.imperial)
        #expect(try dirty().isEmpty)
        try await store.setPreferredUnits(.metric)
        #expect(try dirty() == [SyncPusher.goalsID])
    }

    @Test func masterSwitchSchedulesAndCancelsEveryReminder() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        #expect(try await store.setNotificationsEnabled(true))
        #expect(try store.current().notificationsEnabled)
        #expect(center.times == ["meal-breakfast": "8:0", "meal-lunch": "12:0", "meal-dinner": "18:0"])
        #expect(try await store.setNotificationsEnabled(false) == false)
        #expect(try store.current().notificationsEnabled == false)
        #expect(center.times.isEmpty)
    }

    @Test func deniedPermissionLeavesRemindersOff() async throws {
        center.isAllowed = false
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        #expect(try await store.setNotificationsEnabled(true) == false)
        #expect(try store.current().notificationsEnabled == false)
        #expect(center.times.isEmpty)
    }

    @Test func reminderEditsAreSavedAndRescheduled() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.setNotificationsEnabled(true)
        try await store.toggleReminder(id: "lunch")
        try await store.setReminderTime(id: "dinner", time: "19:15")
        try await store.addReminder(name: " Snack ", time: "15:30")
        try await store.addReminder(name: "  ", time: "16:00")
        let custom = try #require(try store.current().mealReminders.last)
        #expect(try store.current().mealReminders.count == 4)
        #expect(custom.name == "Snack" && custom.time == "15:30" && custom.enabled && !custom.isDefault)
        #expect(center.times == ["meal-breakfast": "8:0", "meal-dinner": "19:15", "meal-\(custom.id)": "15:30"])

        try await store.deleteReminder(id: custom.id)
        try await store.deleteReminder(id: "breakfast")
        #expect(try store.current().mealReminders.map(\.id) == ["breakfast", "lunch", "dinner"])
        #expect(center.times == ["meal-breakfast": "8:0", "meal-dinner": "19:15"])
    }

    @Test func reminderEditsScheduleNothingWhileNotificationsAreOff() async throws {
        let fixture = await AppSessionFixture(), store = try await store(fixture)
        try await store.setReminderTime(id: "lunch", time: "13:00")
        #expect(try store.current().mealReminders[1].time == "13:00")
        #expect(center.times.isEmpty)
    }
}
