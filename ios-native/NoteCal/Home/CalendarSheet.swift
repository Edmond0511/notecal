import NoteCalKit
import SwiftData
import SwiftUI

struct CalendarSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: DayKey
    /// Months from the selected day, so a short month never moves the day for the months after it.
    @State private var monthOffset = 0
    @State private var showsWheel = false
    @State private var wheelDate = Date.now
    @State private var height = 340.0

    var body: some View {
        NavigationStack {
            Group {
                if showsWheel { wheel } else { month }
            }
            .padding(.horizontal)
            .frame(maxHeight: .infinity, alignment: .top)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .principal) { monthButton }
                ToolbarItemGroup(placement: .primaryAction) {
                    if showsWheel {
                        Button("Today") { select(DayKeys.key(for: .now)) }
                    } else {
                        Button("Previous month", systemImage: "chevron.left") { monthOffset -= 1 }
                        Button("Next month", systemImage: "chevron.right") { monthOffset += 1 }
                    }
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: monthOffset)
        .sensoryFeedback(.impact(weight: .light), trigger: showsWheel)
        // The title bar is 76 points tall.
        .presentationDetents([.height(height + 76)])
        .presentationBackground(Color(.systemBackground))
    }

    private var shownDate: Date {
        let selected = DayKeys.date(from: selection) ?? .now
        return DayKeys.calendar.date(byAdding: .month, value: monthOffset, to: selected) ?? selected
    }

    private var monthButton: some View {
        Button {
            wheelDate = shownDate
            showsWheel.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(shownDate.formatted(.dateTime.month(.wide).year().locale(.calendar))).font(.headline)
                Image(systemName: showsWheel ? "chevron.down" : "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(showsWheel ? "Show calendar" : "Open date picker")
    }

    private var month: some View {
        MonthView(month: DayKeys.key(for: shownDate), selection: selection, select: select)
            .padding(.bottom, 16)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            .highPriorityGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                monthOffset += drag.translation.width < 0 ? 1 : -1
            })
    }

    private var wheel: some View {
        VStack {
            DatePicker("Date", selection: $wheelDate, displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .environment(\.locale, .calendar)
            Button { select(DayKeys.key(for: wheelDate)) } label: { Text("Confirm").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .sensoryFeedback(.impact(weight: .light), trigger: selection)
        }
    }

    private func select(_ day: DayKey) {
        selection = day
        dismiss()
    }
}

private struct MonthView: View {
    let month: DayKey
    let selection: DayKey
    let select: (DayKey) -> Void
    private let days: [DayKey]
    /// Every month is as tall as one with six weeks, so the sheet and its month buttons stay put.
    private var rowHeight: Double { 276 / Double(days.count / 7) - 2 }
    @Query private var entries: [FoodEntryRecord]
    @Query private var goals: [GoalsRecord]

    init(month: DayKey, selection: DayKey, select: @escaping (DayKey) -> Void) {
        (self.month, self.selection, self.select) = (month, selection, select)
        days = CalendarMonth.grid(containing: month)
        let (first, last) = (days.first ?? month, days.last ?? month)
        _entries = Query(filter: #Predicate { $0.date >= first && $0.date <= last })
    }

    var body: some View {
        let target = goals.first.map { $0.manualTargets?.kcal ?? $0.targetKcal } ?? 0
        let today = DayKeys.key(for: .now)
        let kcal = entries.reduce(into: [DayKey: Double]()) { sums, entry in
            if entry.status == .ok { sums[entry.date, default: 0] += entry.inlineKcal ?? 0 }
        }
        VStack(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 0), count: 7), spacing: 2) {
                ForEach(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], id: \.self) {
                    Text($0).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                ForEach(days, id: \.self) { day in
                    cell(day, isToday: day == today, kcal: target > 0 ? kcal[day] ?? 0 : 0, target: target)
                }
            }
            HStack(spacing: 24) {
                key("Under", .under, fill: 0.6)
                key("On goal", .onGoal, fill: 1)
                key("Over", .over, fill: 1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func cell(_ day: DayKey, isToday: Bool, kcal: Double, target: Double) -> some View {
        let isSelected = day == selection, isInMonth = day.prefix(6) == month.prefix(6)
        let status = isInMonth ? CalendarMonth.Status(consumed: kcal, target: target) : nil
        return Button { select(day) } label: {
            Text(String(Int(day.suffix(2)) ?? 0))
                .font(.callout.weight(isSelected || isToday ? .semibold : .regular))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : isInMonth || isToday ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .frame(width: 26, height: 26)
                .frame(width: 38, height: 38)
                .background {
                    // The sheet's glass washes `.primary` fills out to grey.
                    if isSelected { Circle().fill(Color.accentColor).padding(status == nil ? 0 : 5) } else if isToday { Circle().fill(.quaternary).padding(status == nil ? 0 : 5) }
                }
                .overlay { if let status { ProgressRing(value: kcal, target: target, lineWidth: 3, color: status.color) } }
                .frame(maxWidth: .infinity, minHeight: rowHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label(day, isToday: isToday, isSelected: isSelected, kcal: kcal, status: status))
    }

    private func key(_ title: String, _ status: CalendarMonth.Status, fill: Double) -> some View {
        HStack(spacing: 4) {
            ProgressRing(value: fill, target: 1, lineWidth: 3, color: status.color).frame(width: 16, height: 16).accessibilityHidden(true)
            Text(title)
        }
    }

    private func label(_ day: DayKey, isToday: Bool, isSelected: Bool, kcal: Double, status: CalendarMonth.Status?) -> String {
        var parts = [DayKeys.date(from: day)?.formatted(.dateTime.month(.wide).day().locale(.calendar)) ?? day]
        if isToday { parts.append("today") }
        if isSelected { parts.append("selected") }
        if kcal > 0 { parts.append("\(NumberFormat.jsString(NumberFormat.jsRound(kcal))) calories") }
        switch status {
        case .under: parts.append("under goal")
        case .onGoal: parts.append("on goal")
        case .over: parts.append("over goal")
        case nil: break
        }
        return parts.joined(separator: ", ")
    }
}

private extension CalendarMonth.Status {
    var color: Color {
        switch self {
        case .under: Color(hex: 0xF7A35C)
        case .onGoal: Color(hex: 0x4FB5A5)
        case .over: Color(hex: 0xF56F7C)
        }
    }
}

private extension Locale {
    static let calendar = Locale(identifier: "en_US")
}

#Preview {
    @Previewable @State var day = DayKeys.key(for: .now)
    CalendarSheet(selection: $day).modelContainer(for: [FoodEntryRecord.self, GoalsRecord.self], inMemory: true)
}
