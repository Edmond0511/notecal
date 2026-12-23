import Foundation

public enum SettingsFormat {
    /// "3:05 PM", "Yesterday at 3:05 PM" or "Jan 5 at 3:05 PM", with the time and date as `locale` writes them.
    public static func syncTime(_ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let time = date.formatted(style.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "Yesterday at \(time)" }
        style = style.month(.abbreviated).day()
        return "\(date.formatted(style)) at \(time)"
    }

    /// `time` is "HH:mm", as in `MealReminder`. Noon when it cannot be read.
    public static func date(fromTime time: String, on day: Date = .now, calendar: Calendar = .current) -> Date {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        let (hour, minute) = parts.count == 2 ? (parts[0], parts[1]) : (12, 0)
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }

    public static func time(from date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
