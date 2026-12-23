import Foundation

public enum CalendarMonth {
    public enum Status: Sendable {
        case under, onGoal, over

        /// Nil without food or a target.
        public init?(consumed: Double, target: Double) {
            guard target > 0, consumed > 0 else { return nil }
            self = consumed > target ? .over : consumed >= target * 0.9 ? .onGoal : .under
        }
    }

    /// Five or six weeks from Sunday, including the days of the neighboring months that fill them.
    public static func grid(containing day: DayKey, calendar: Calendar = .current) -> [DayKey] {
        guard let date = DayKeys.date(from: day, calendar: calendar),
              let month = calendar.dateInterval(of: .month, for: date),
              let length = calendar.range(of: .day, in: .month, for: date)?.count else { return [] }
        let first = DayKeys.key(for: month.start, calendar: calendar)
        let leading = calendar.component(.weekday, from: month.start) - 1
        let count = leading + length <= 35 ? 35 : 42
        return (0..<count).compactMap { DayKeys.adding(days: $0 - leading, to: first, calendar: calendar) }
    }
}
