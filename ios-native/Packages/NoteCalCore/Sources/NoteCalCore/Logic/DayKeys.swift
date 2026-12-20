import Foundation

public enum DayKeys {
    /// RN keys are Gregorian in the device's time zone, whatever calendar the phone shows.
    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    public static func key(for date: Date, calendar: Calendar = DayKeys.calendar) -> DayKey {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func date(from key: DayKey, calendar: Calendar = DayKeys.calendar) -> Date? {
        guard key.count == 8, let value = Int(key) else { return nil }
        let parts = DateComponents(year: value / 10000, month: value / 100 % 100, day: value % 100)
        return calendar.date(from: parts)
    }

    public static func adding(days: Int, to key: DayKey, calendar: Calendar = DayKeys.calendar) -> DayKey? {
        guard let start = date(from: key, calendar: calendar),
              let shifted = calendar.date(byAdding: .day, value: days, to: start) else { return nil }
        return self.key(for: shifted, calendar: calendar)
    }

    public static func days(from start: DayKey, to end: DayKey, calendar: Calendar = DayKeys.calendar) -> Int? {
        guard let from = date(from: start, calendar: calendar), let to = date(from: end, calendar: calendar) else { return nil }
        return calendar.dateComponents([.day], from: from, to: to).day
    }
}

/// RN ids are `Date.now().toString()`; this keeps that shape but never repeats within one process.
public final class RecordIDs: @unchecked Sendable {
    public static let shared = RecordIDs()

    private let lock = NSLock()
    private var last: Int64 = 0
    private let now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = { Date() }) { self.now = now }

    public func next() -> String {
        lock.lock()
        defer { lock.unlock() }
        last = max(last + 1, Int64((now().timeIntervalSince1970 * 1000).rounded(.down)))
        return String(last)
    }
}
