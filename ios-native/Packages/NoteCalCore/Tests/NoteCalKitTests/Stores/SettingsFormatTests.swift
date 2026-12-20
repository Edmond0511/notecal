import Foundation
import Testing
@testable import NoteCalKit

struct SettingsFormatTests {
    private let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute))!
    }

    @Test(arguments: [
        ("en_US", 15, "3:05 PM"), ("en_US", 14, "yesterday at 3:05 PM"), ("en_US", 5, "Jan 5 at 3:05 PM"),
        ("en_GB", 15, "15:05"), ("en_GB", 5, "5 Jan at 15:05"),
    ])
    func showsTheLastSyncInTheDeviceLocale(locale: String, day: Int, expected: String) {
        let text = SettingsFormat.syncTime(date(day, 15, 5), now: date(15, 16, 0), calendar: calendar, locale: Locale(identifier: locale))
        #expect(text.replacing("\u{202F}", with: " ") == expected)
    }

    @Test(arguments: ["00:00", "08:05", "18:30"])
    func reminderTimesSurviveTheTimePicker(time: String) {
        let picked = SettingsFormat.date(fromTime: time, on: date(15, 10, 0), calendar: calendar)
        #expect(SettingsFormat.time(from: picked, calendar: calendar) == time)
    }
}
