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
        // Fits six weeks on the smallest phone, where half the screen does not.
        .presentationDetents([.height(430), .large])
    }

    private var shownDate: Date {
        let selected = DayKeys.date(from: selection) ?? .now
        return Calendar.current.date(byAdding: .month, value: monthOffset, to: selected) ?? selected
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
        VStack(spacing: 12) {
            MonthGrid(month: DayKeys.key(for: shownDate), selection: selection, select: select)
                .highPriorityGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                    monthOffset += drag.translation.width < 0 ? 1 : -1
                })
            NavigationLink { CalendarLegendView() } label: { Label("Calendar Legend", systemImage: "info.circle") }
                .font(.subheadline)
        }
    }

    private var wheel: some View {
        VStack {
            DatePicker("Date", selection: $wheelDate, displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .environment(\.locale, .calendar)
            Button { select(DayKeys.key(for: wheelDate)) } label: { Text("Confirm").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .sensoryFeedback(.impact(weight: .light), trigger: selection)
        }
    }

    private func select(_ day: DayKey) {
        selection = day
        dismiss()
    }
}

private struct MonthGrid: View {
    let month: DayKey
    let selection: DayKey
    let select: (DayKey) -> Void
    private let days: [DayKey]
    @Query private var entries: [FoodEntryRecord]
    @Query private var goals: [GoalsRecord]

    init(month: DayKey, selection: DayKey, select: @escaping (DayKey) -> Void) {
        (self.month, self.selection, self.select) = (month, selection, select)
        days = CalendarDots.monthGrid(containing: month)
        let (first, last) = (days.first ?? month, days.last ?? month)
        _entries = Query(filter: #Predicate { $0.date >= first && $0.date <= last })
    }

    var body: some View {
        let target = goals.first.map { $0.manualTargets?.kcal ?? $0.targetKcal } ?? 0
        let today = DayKeys.key(for: .now)
        let kcal = entries.reduce(into: [DayKey: Double]()) { sums, entry in
            if entry.status == .ok { sums[entry.date, default: 0] += entry.inlineKcal ?? 0 }
        }
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 0), count: 7), spacing: 0) {
            ForEach(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], id: \.self) {
                Text($0).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            ForEach(days, id: \.self) { day in
                cell(day, isToday: day == today, kcal: target > 0 ? kcal[day] ?? 0 : 0, target: target)
            }
        }
    }

    private func cell(_ day: DayKey, isToday: Bool, kcal: Double, target: Double) -> some View {
        let isSelected = day == selection, isInMonth = day.prefix(6) == month.prefix(6)
        let dot = isInMonth ? CalendarDots.dot(consumed: kcal, target: target) : nil
        return Button { select(day) } label: {
            VStack(spacing: 2) {
                Text(String(Int(day.suffix(2)) ?? 0))
                    .font(.system(size: 16, weight: isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : isInMonth || isToday ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                    .frame(width: 34, height: 34)
                    .background { if isSelected { Circle().fill(Color.onboardingAccent) } }
                    .overlay { if isToday, !isSelected { Circle().strokeBorder(Color.onboardingAccent, lineWidth: 1.5) } }
                Circle().fill(dot?.color ?? .clear).frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label(day, isToday: isToday, isSelected: isSelected, kcal: kcal))
    }

    private func label(_ day: DayKey, isToday: Bool, isSelected: Bool, kcal: Double) -> String {
        var parts = [DayKeys.date(from: day)?.formatted(.dateTime.month(.wide).day().locale(.calendar)) ?? day]
        if isToday { parts.append("today") }
        if isSelected { parts.append("selected") }
        if kcal > 0 { parts.append("\(NumberFormat.jsString(NumberFormat.jsRound(kcal))) calories") }
        return parts.joined(separator: ", ")
    }
}

private extension Locale {
    static let calendar = Locale(identifier: "en_US")
}

#Preview {
    @Previewable @State var day = DayKeys.key(for: .now)
    CalendarSheet(selection: $day).modelContainer(for: [FoodEntryRecord.self, GoalsRecord.self], inMemory: true)
}
