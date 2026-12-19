import Foundation

extension DayKeys {
    /// "Today" or "Mon, Jan 15". Always English, like the rest of the app.
    public static func title(for key: DayKey, today: DayKey) -> String {
        guard key != today, let date = date(from: key) else { return "Today" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(Locale(identifier: "en_US")))
    }
}
