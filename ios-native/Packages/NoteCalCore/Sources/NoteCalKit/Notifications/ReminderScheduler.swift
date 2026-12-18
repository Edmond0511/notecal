import NoteCalCore
import UserNotifications
import os

@MainActor public final class ReminderScheduler {
    private let center: any NotificationCenterClient
    private let logger = Logger(subsystem: "NoteCal", category: "Notifications")
    // Bumped on every apply so an older one still awaiting the center cannot re-add cancelled reminders.
    private var generation = 0

    public init(center: any NotificationCenterClient = SystemNotificationCenterClient()) {
        self.center = center
    }

    public func requestPermission() async -> Bool {
        do {
            return try await center.requestAuthorization()
        } catch {
            logger.error("Notification permission request failed: \(error)")
            return false
        }
    }

    public func apply(reminders: [MealReminder], enabled: Bool) async throws {
        cancelAll()
        guard enabled else { return }
        let current = generation
        for request in reminders.filter(\.enabled).compactMap(makeRequest) {
            guard current == generation else { return }
            try await center.add(request)
        }
    }

    public func cancel(id: String) {
        center.removePending(identifiers: [Self.identifier(for: id)])
    }

    public func cancelAll() {
        generation += 1
        center.removeAllPending()
    }

    private func makeRequest(for reminder: MealReminder) -> UNNotificationRequest? {
        guard let time = Self.parseTime(reminder.time) else {
            logger.error("Skipping reminder with invalid time \(reminder.time)")
            return nil
        }
        let content = UNMutableNotificationContent()
        (content.title, content.body) = Self.text(for: reminder.name)
        content.sound = .default
        return UNNotificationRequest(
            identifier: Self.identifier(for: reminder.id), content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        )
    }

    // Same identifiers as the RN app, so reminders it scheduled are replaced after the update.
    private static func identifier(for id: String) -> String { "meal-\(id)" }

    private static func parseTime(_ time: String) -> DateComponents? {
        let parts = time.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 2, let hour = parts[0], let minute = parts[1],
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return DateComponents(hour: hour, minute: minute)
    }

    private static func text(for name: String) -> (title: String, body: String) {
        switch name.lowercased() {
        case "breakfast": ("Breakfast Time", "Good morning! Start your day right \u{2014} log your breakfast")
        case "lunch": ("Lunchtime", "Lunchtime! Stay on track with your goals")
        case "dinner": ("Dinner Time", "Time for dinner! Keep up the great work")
        default: ("Time for \(name)", "Time for \(name)! Stay on track with your goals")
        }
    }
}
