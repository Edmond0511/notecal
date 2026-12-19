import Foundation

public enum CalendarDots {
    public enum Dot: Equatable, Sendable { case green, yellow, red }

    public static func dot(consumed: Double, target: Double) -> Dot? {
        guard target > 0, consumed > 0 else { return nil }
        let ratio = consumed / target
        return ratio >= 0.9 ? .green : ratio >= 0.5 ? .yellow : .red
    }

    /// Five or six weeks from Sunday, including the days of the neighboring months that fill them.
    public static func monthGrid(containing day: DayKey, calendar: Calendar = .current) -> [DayKey] {
        guard let date = DayKeys.date(from: day, calendar: calendar),
              let month = calendar.dateInterval(of: .month, for: date),
              let length = calendar.range(of: .day, in: .month, for: date)?.count else { return [] }
        let first = DayKeys.key(for: month.start, calendar: calendar)
        let leading = calendar.component(.weekday, from: month.start) - 1
        let count = leading + length <= 35 ? 35 : 42
        return (0..<count).compactMap { DayKeys.adding(days: $0 - leading, to: first, calendar: calendar) }
    }
}
