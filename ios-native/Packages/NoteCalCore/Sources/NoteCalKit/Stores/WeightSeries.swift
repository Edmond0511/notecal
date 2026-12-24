import Foundation
import NoteCalCore

/// What the weight graph shows for one time range, in the user's units.
public struct WeightSeries {
    public enum Range: CaseIterable, Sendable {
        case month, quarter, all

        public var title: String {
            switch self { case .month: "Last 30 Days"; case .quarter: "Last 90 Days"; case .all: "All Time" }
        }

        var days: Int? { switch self { case .month: 30; case .quarter: 90; case .all: nil } }
    }

    public struct Point: Identifiable, Equatable, Sendable {
        public let day: DayKey, date: Date, weight: Double, trend: Double
        public var id: DayKey { day }
    }

    /// How fast the trend follows new weights. Daily water weight mostly evens out within a week.
    private static let trendDays = 7.0

    /// One point a day, inside the range.
    public let points: [Point]
    /// The last point before the range, so that the line enters from the edge.
    public let lead: Point?
    public let latest: Point?
    public let dates: ClosedRange<Date>
    public let dateLabels: [Date]
    public let labelsMonths: Bool
    public let ticks: [Double]
    /// Nil when drawing it would flatten the line.
    public let target: Double?
    public let summary: String

    public init(entries: [WeightEntry], range: Range, units: UnitSystem, goals: UserGoals?, today: DayKey = DayKeys.key(for: .now)) {
        let all = Self.points(entries, units)
        let end = max(today, all.last?.day ?? today)
        let start = range.days.flatMap { DayKeys.adding(days: -$0, to: today) }
            ?? min(all.first?.day ?? end, DayKeys.adding(days: -7, to: end) ?? end)
        points = all.filter { $0.day >= start }
        lead = all.last { $0.day < start }
        latest = all.last

        let startDate = DayKeys.date(from: start) ?? .now, endDate = DayKeys.date(from: end) ?? .now
        let length = endDate.timeIntervalSince(startDate), days = DayKeys.days(from: start, to: end) ?? 0
        dates = startDate.addingTimeInterval(-length * 0.02)...endDate.addingTimeInterval(length * 0.03)
        labelsMonths = days > 60
        dateLabels = labelsMonths ? Self.monthStarts(in: startDate...endDate) : Self.dayLabels(until: end, days: days)

        let goal = goals?.targetWeightKg.map { WeightFormat.display($0, units) }
        (ticks, target) = Self.scale(points.isEmpty ? [latest?.weight ?? 0] : points.flatMap { [$0.weight, $0.trend] }, target: goal, units)
        summary = [Self.change(points, latest, range, units, today), Self.distance(latest?.weight, to: goal, goals?.goalType, units)]
            .compactMap(\.self).joined(separator: " · ")
    }

    public func nearest(to date: Date) -> Point? {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    private static func points(_ entries: [WeightEntry], _ units: UnitSystem) -> [Point] {
        let latestPerDay = Dictionary(entries.map { ($0.date, $0) }) { $0.createdAt > $1.createdAt ? $0 : $1 }
        var previous: (date: Date, trendKg: Double)?
        return latestPerDay.values.sorted { $0.date < $1.date }.compactMap { entry in
            guard let date = DayKeys.date(from: entry.date) else { return nil }
            var trendKg = entry.weightKg
            if let previous {
                let days = date.timeIntervalSince(previous.date) / 86400
                trendKg = previous.trendKg + (entry.weightKg - previous.trendKg) * (1 - exp(-days / trendDays))
            }
            previous = (date, trendKg)
            return Point(day: entry.date, date: date, weight: WeightFormat.display(entry.weightKg, units),
                         trend: units == .imperial ? GoalsCalculator.kgToLbs(trendKg) : trendKg)
        }
    }

    private static func scale(_ values: [Double], target: Double?, _ units: UnitSystem) -> (ticks: [Double], target: Double?) {
        var low = values.min() ?? 0, high = values.max() ?? 0
        // Keeps a change of a few hundred grams from looking dramatic.
        let span = max(high - low, units == .imperial ? 4 : 2), middle = (low + high) / 2
        (low, high) = (middle - span / 2, middle + span / 2)
        var shown: Double?
        if let target, max(high, target) - min(low, target) <= span * 2 { (low, high, shown) = (min(low, target), max(high, target), target) }
        let step = [0.5, 1, 2, 5, 10, 20, 50].first { (high - low) / $0 <= 5 } ?? 100
        let first = Int((low / step).rounded(.down)), last = Int((high / step).rounded(.up))
        return ((first...last).map { Double($0) * step }, shown)
    }

    private static func monthStarts(in dates: ClosedRange<Date>) -> [Date] {
        let calendar = DayKeys.calendar
        var months: [Date] = []
        var month = calendar.dateInterval(of: .month, for: dates.lowerBound)?.end
        while let start = month, start <= dates.upperBound {
            months.append(start)
            month = calendar.date(byAdding: .month, value: 1, to: start)
        }
        let step = months.count / 6 + 1
        return stride(from: 0, to: months.count, by: step).map { months[$0] }
    }

    /// Stays clear of both edges, where a label would be cut off.
    private static func dayLabels(until end: DayKey, days: Int) -> [Date] {
        stride(from: max(days / 6, 1), through: days * 9 / 10, by: max(days / 4, 2)).reversed()
            .compactMap { DayKeys.adding(days: -$0, to: end).flatMap { DayKeys.date(from: $0) } }
    }

    private static func change(_ points: [Point], _ latest: Point?, _ range: Range, _ units: UnitSystem, _ today: DayKey) -> String? {
        guard let first = points.first, let last = points.last, points.count > 1 else {
            return latest.map { "Logged \(WeightFormat.dateLabel($0.day, today: today))" }
        }
        let period = range.days.map { "in \($0) days" } ?? "since \(WeightFormat.dateLabel(first.day, today: today))"
        let change = last.trend - first.trend, size = NumberFormat.toFixed(abs(change), 1)
        return size == "0.0" ? "No change \(period)" : "\(change < 0 ? "Down" : "Up") \(size) \(WeightFormat.unit(units)) \(period)"
    }

    private static func distance(_ weight: Double?, to target: Double?, _ goal: GoalType?, _ units: UnitSystem) -> String? {
        guard let weight, let target else { return nil }
        if weight == target || goal == .lose && weight < target || goal == .gain && weight > target { return "Target reached" }
        return "\(NumberFormat.toFixed(abs(weight - target), 1)) \(WeightFormat.unit(units)) to target"
    }
}
