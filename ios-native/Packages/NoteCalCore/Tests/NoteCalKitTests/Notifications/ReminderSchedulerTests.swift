import NoteCalCore
import Testing
import UserNotifications
@testable import NoteCalKit

@MainActor private final class FakeCenter: NotificationCenterClient {
    struct Failure: Error {}
    var pending: [String: UNNotificationRequest] = [:]
    var permission: Bool? = true
    var addFails = false
    var duringAdd: (() async throws -> Void)?

    func requestAuthorization() async throws -> Bool {
        guard let permission else { throw Failure() }
        return permission
    }
    func add(_ request: UNNotificationRequest) async throws {
        if addFails { throw Failure() }
        pending[request.identifier] = request
        let hook = duringAdd
        duringAdd = nil
        try await hook?()
    }
    func removePending(identifiers: [String]) { identifiers.forEach { pending[$0] = nil } }
    func removeAllPending() { pending = [:] }

    func time(_ id: String) -> DateComponents? {
        (pending[id]?.trigger as? UNCalendarNotificationTrigger)?.dateComponents
    }
}

@MainActor struct ReminderSchedulerTests {
    private let center = FakeCenter()
    private let scheduler: ReminderScheduler
    private let defaults = AppSettings().mealReminders

    init() { scheduler = ReminderScheduler(center: center) }

    private func custom(name: String = "Snack", time: String = "15:30") -> MealReminder {
        MealReminder(id: "c1", name: name, time: time, enabled: true, isDefault: false)
    }

    @Test(arguments: [
        ("meal-breakfast", 8, "Breakfast Time", "Good morning! Start your day right \u{2014} log your breakfast"),
        ("meal-lunch", 12, "Lunchtime", "Lunchtime! Stay on track with your goals"),
        ("meal-dinner", 18, "Dinner Time", "Time for dinner! Keep up the great work"),
    ])
    func schedulesDefaultsDaily(id: String, hour: Int, title: String, body: String) async throws {
        try await scheduler.apply(reminders: defaults, enabled: true)
        #expect(center.pending.count == 3)
        let request = try #require(center.pending[id])
        #expect(request.content.title == title)
        #expect(request.content.body == body)
        #expect(request.content.sound == .default)
        #expect(request.trigger?.repeats == true)
        #expect(center.time(id) == DateComponents(hour: hour, minute: 0))
    }

    @Test func customReminderUsesItsName() async throws {
        try await scheduler.apply(reminders: [custom()], enabled: true)
        let content = try #require(center.pending["meal-c1"]?.content)
        #expect(content.title == "Time for Snack")
        #expect(content.body == "Time for Snack! Stay on track with your goals")
        #expect(center.time("meal-c1") == DateComponents(hour: 15, minute: 30))
    }

    @Test func cancelsDisabledAndRemoved() async throws {
        try await scheduler.apply(reminders: defaults + [custom()], enabled: true)
        var changed = defaults
        changed[1].enabled = false
        changed[2].time = "19:15"
        try await scheduler.apply(reminders: changed, enabled: true)
        #expect(Set(center.pending.keys) == ["meal-breakfast", "meal-dinner"])
        #expect(center.time("meal-dinner") == DateComponents(hour: 19, minute: 15))
    }

    @Test func masterSwitchOffCancelsAll() async throws {
        try await scheduler.apply(reminders: defaults, enabled: true)
        try await scheduler.apply(reminders: defaults, enabled: false)
        #expect(center.pending.isEmpty)
    }

    @Test func cancelRemovesOnlyThatReminder() async throws {
        try await scheduler.apply(reminders: defaults, enabled: true)
        scheduler.cancel(id: "lunch")
        #expect(Set(center.pending.keys) == ["meal-breakfast", "meal-dinner"])
    }

    @Test(arguments: ["", "8", "24:00", "12:60", "-1:00", "ab:cd", "08:00:00", ":30"])
    func ignoresInvalidTime(time: String) async throws {
        try await scheduler.apply(reminders: [custom(time: time)] + defaults, enabled: true)
        #expect(center.pending.count == 3)
        #expect(center.pending["meal-c1"] == nil)
    }

    @Test func switchingOffMidScheduleStopsTheOlderApply() async throws {
        center.duringAdd = { [scheduler, defaults] in try await scheduler.apply(reminders: defaults, enabled: false) }
        try await scheduler.apply(reminders: defaults, enabled: true)
        #expect(center.pending.isEmpty)
    }

    @Test func applyThrowsWhenTheCenterRejects() async {
        center.addFails = true
        await #expect(throws: FakeCenter.Failure.self) { try await scheduler.apply(reminders: defaults, enabled: true) }
    }

    @Test(arguments: [(true, true), (false, false), (nil, false)] as [(Bool?, Bool)])
    func permissionResult(reply: Bool?, expected: Bool) async {
        center.permission = reply
        #expect(await scheduler.requestPermission() == expected)
    }
}
