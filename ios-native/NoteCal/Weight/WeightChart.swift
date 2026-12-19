import Charts
import NoteCalKit
import SwiftUI

struct WeightChart: View {
    enum Range: String, CaseIterable { case month = "30d", quarter = "90d", all = "All" }

    private struct Point: Identifiable { var id: String, date: Date, weight: Double }

    let entries: [WeightEntry]
    let range: Range
    let units: UnitSystem
    let targetKg: Double?

    var body: some View {
        let points = points
        if points.isEmpty {
            VStack(spacing: 4) {
                Text("No weight data yet").foregroundStyle(.secondary)
                Text("Log your first weight to see your progress").font(.footnote).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, minHeight: 220)
        } else {
            chart(points)
        }
    }

    private func chart(_ points: [Point]) -> some View {
        let target = targetKg.map { WeightFormat.display($0, units) }
        let values = points.map(\.weight) + [target].compactMap { $0 }
        let (low, high) = (values.min() ?? 0, values.max() ?? 0)
        let padding = (high > low ? high - low : 1) * 0.15
        let (bottom, top) = (low - padding, high + padding)
        return Chart {
            if let target {
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(.green.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    .annotation(position: .top, alignment: .trailing) { Text("Target").font(.caption2).foregroundStyle(.green) }
            }
            ForEach(points) { point in
                LineMark(x: .value("Date", point.date), y: .value("Weight", point.weight))
                    .interpolationMethod(.cardinal(tension: 0.4))
                PointMark(x: .value("Date", point.date), y: .value("Weight", point.weight))
                    .symbolSize(point.id == points.last?.id ? 90 : 40)
            }
        }
        .chartYScale(domain: bottom...top)
        .chartYAxis {
            AxisMarks(position: .leading, values: (0...4).map { bottom + (top - bottom) * Double($0) / 4 }) { value in
                AxisGridLine()
                AxisValueLabel { if let tick = value.as(Double.self) { Text(NumberFormat.toFixed(tick, 1)) } }
            }
        }
        .chartXAxis { AxisMarks(values: labelDates(points)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).day(), anchor: .top) } }
        // Room for the first and last label.
        .chartXScale(range: .plotDimension(padding: 20))
        .frame(height: 200)
        .padding(.vertical, 8)
    }

    private var points: [Point] {
        let days: Int? = switch range { case .month: 30; case .quarter: 90; case .all: nil }
        let cutoff = days.flatMap { DayKeys.adding(days: -$0, to: DayKeys.key(for: .now)) } ?? ""
        return entries.filter { $0.date >= cutoff }
            .sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }
            .compactMap { entry in
                DayKeys.date(from: entry.date).map { Point(id: entry.id, date: $0, weight: WeightFormat.display(entry.weightKg, units)) }
            }
    }

    private func labelDates(_ points: [Point]) -> [Date] {
        guard points.count > 5 else { return points.map(\.date) }
        return (0..<5).map { points[Int((Double($0 * (points.count - 1)) / 4).rounded())].date }
    }
}

#Preview {
    let weights = [82.0, 81.4, 81.7, 80.9, 80.2, 80.4, 79.8]
    let entries = weights.enumerated().map { index, weight in
        WeightEntry(id: "\(index)", date: DayKeys.key(for: .now.addingTimeInterval(Double(index - 6) * 4 * 86400)), weightKg: weight, createdAt: .now)
    }
    return WeightChart(entries: entries, range: .month, units: .metric, targetKg: 78).padding()
}
