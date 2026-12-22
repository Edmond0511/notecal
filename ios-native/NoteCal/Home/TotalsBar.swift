import NoteCalKit
import SwiftData
import SwiftUI

struct TotalsBar: View {
    let date: DayKey
    let sheetZoom: Namespace.ID
    let action: () -> Void
    @Query private var entries: [FoodEntryRecord]

    init(date: DayKey, sheetZoom: Namespace.ID, action: @escaping () -> Void) {
        (self.date, self.sheetZoom, self.action) = (date, sheetZoom, action)
        _entries = Query(filter: #Predicate { $0.date == date })
    }

    var body: some View {
        let totals = DailyTotals.compute(for: date, entries: entries.map(\.value))
        Button(action: action) {
            HStack(spacing: 0) {
                total(totals.kcal, maxDigits: 5, "flame.fill", .onboardingCalories)
                Divider()
                total(totals.protein, maxDigits: 4, "fish.fill", .onboardingProtein)
                Divider()
                total(totals.fat, maxDigits: 4, "drop.fill", .onboardingFat)
                Divider()
                total(totals.carbs, maxDigits: 4, "leaf.fill", .onboardingCarbs)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .contentShape(.capsule)
            // Applied after the glass, the zoom cannot find its source and grows from the screen center.
            .matchedTransitionSource(id: HomeSheet.goals, in: sheetZoom)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Daily Progress")
        .accessibilityValue("\(text(totals.kcal, 5)) calories, \(text(totals.protein, 4)) grams protein, \(text(totals.fat, 4)) grams fat, \(text(totals.carbs, 4)) grams carbs")
    }

    private func total(_ value: Double, maxDigits: Int, _ symbol: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(text(value, maxDigits))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: value))
                .animation(.easeOut(duration: 0.3), value: value)
            Image(systemName: symbol).font(.caption).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
    }

    private func text(_ value: Double, _ maxDigits: Int) -> String { NumberFormat.truncateNumber(value, maxDigits: maxDigits) }
}

#Preview { @Previewable @Namespace var zoom; TotalsBar(date: DayKeys.key(for: .now), sheetZoom: zoom) {}.padding().modelContainer(for: FoodEntryRecord.self, inMemory: true) }
