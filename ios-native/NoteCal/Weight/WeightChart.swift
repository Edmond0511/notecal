import Charts
import NoteCalKit
import SwiftUI

/// The trend as a line, over a dot for every weight.
struct WeightChart: View {
    private static let targetColor = Color(hex: 0x4FB5A5)

    let series: WeightSeries
    @Binding var selectedDate: Date?

    private var line: [WeightSeries.Point] { [series.lead].compactMap(\.self) + series.points }
    private var bounds: ClosedRange<Double> { (series.ticks.first ?? 0)...(series.ticks.last ?? 1) }

    var body: some View {
        let selected = selectedDate.flatMap(series.nearest)
        Chart {
            if let target = series.target {
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(Self.targetColor)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 6]))
                    .annotation(position: .top, alignment: .leading, spacing: 4, overflowResolution: .init(x: .fit(to: .plot), y: .fit(to: .plot))) {
                        Text("Target \(NumberFormat.jsString(target))").font(.caption.weight(.semibold)).foregroundStyle(Self.targetColor)
                    }
            }
            if let selected {
                RuleMark(x: .value("Date", selected.date)).foregroundStyle(.quaternary).lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(series.points) { point in
                PointMark(x: .value("Date", point.date), y: .value("Weight", point.weight))
                    .symbolSize(24)
                    .foregroundStyle(Color(light: Color(.systemGray3), dark: Color(.systemGray)))
            }
            ForEach(line) { point in
                LineMark(x: .value("Date", point.date), y: .value("Trend", point.trend))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.primary)
            }
            if let marked = selected ?? series.points.last {
                PointMark(x: .value("Date", marked.date), y: .value("Weight", marked.weight))
                    .symbol { Circle().fill(Color.primary).stroke(Color(.secondarySystemGroupedBackground), lineWidth: 3).frame(width: 13, height: 13) }
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: series.dates)
        .chartYScale(domain: bounds)
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: series.dateLabels) { _ in
                AxisValueLabel(format: series.labelsMonths ? .dateTime.month(.abbreviated) : .dateTime.month(.abbreviated).day())
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: series.ticks) { _ in
                AxisGridLine().foregroundStyle(Color(light: Color(.systemGray5), dark: Color(.systemGray4)))
                AxisValueLabel().font(.caption).foregroundStyle(Color.secondary)
            }
        }
        .chartPlotStyle { $0.clipped() }
        .overlay {
            if series.points.isEmpty {
                Text("Nothing logged in this period")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .background(Color(.secondarySystemGroupedBackground))
            }
        }
        .frame(height: 220)
        // Larger date labels would run into each other.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.selection, trigger: selected?.id) { _, new in new != nil }
    }
}

#Preview {
    let weights = [82.0, 81.4, 81.7, 80.9, 80.2, 80.4, 79.8]
    let entries = weights.enumerated().map { index, weight in
        WeightEntry(id: "\(index)", date: DayKeys.key(for: .now.addingTimeInterval(Double(index - 6) * 4 * 86400)), weightKg: weight, createdAt: .now)
    }
    WeightChart(series: WeightSeries(entries: entries, range: .month, units: .metric, goals: nil), selectedDate: .constant(nil)).padding()
}
