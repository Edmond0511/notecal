import NoteCalKit
import SwiftData
import SwiftUI

struct WaterSheet: View {
    @Environment(AppSession.self) private var session
    let date: DayKey
    @Query private var entries: [FoodEntryRecord]
    @Query private var goals: [GoalsRecord]
    @State private var amount: String
    @State private var isFresh = true
    @State private var unit: WaterUnits.WaterUnit
    @State private var errorMessage: String?
    @State private var logs = 0

    init(date: DayKey, unit: WaterUnits.WaterUnit) {
        self.date = date
        _unit = State(initialValue: unit)
        _amount = State(initialValue: WaterUnits.formatInUnit(WaterUnits.glassMl, unit))
        _entries = Query(filter: #Predicate { $0.date == date })
    }

    var body: some View {
        LogSheet("Log Water", actionTitle: "Log Water", isDisabled: amountMl <= 0, action: log) {
            progress
            VStack(spacing: 16) {
                input
                AmountKeypad(text: $amount, isFresh: $isFresh)
            }
            .detailCard()
        }
        .weightErrorAlert($errorMessage)
        .sensoryFeedback(.selection, trigger: unit)
        .sensoryFeedback(.success, trigger: logs)
    }

    private var progress: some View {
        let current = DailyTotals.compute(for: date, entries: entries.map(\.value)).water ?? 0
        let target = goals.first?.manualTargets?.water ?? (goals.first?.sex == .female ? 2700 : 3700)
        let color = ItemMath.Nutrient.water.color
        return HStack(spacing: 24) {
            ZStack {
                // The amount about to be added.
                ProgressRing(value: current + amountMl, target: target, lineWidth: 12, color: color.opacity(0.45))
                ProgressRing(value: current, target: target, lineWidth: 12, color: color)
                NutrientIcon(.water, size: 40).dynamicTypeSize(.large)
            }
            .frame(width: 112, height: 112)
            VStack(alignment: .leading, spacing: 4) {
                Text("Water").font(.headline)
                Text("\(Text(NumberFormat.formatWater(current).text).font(.largeTitle.bold()).foregroundStyle(.primary)) / \(NumberFormat.formatWater(target).text)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: current))
                    .animation(.easeOut(duration: 0.3), value: current)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .detailCard()
        .accessibilityElement()
        .accessibilityLabel("Water, \(NumberFormat.formatWater(current).text) of \(NumberFormat.formatWater(target).text)")
    }

    private var input: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(amount.isEmpty ? "0" : amount)
                .font(.system(size: 44, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel("Amount")
                .accessibilityValue("\(amount.isEmpty ? "0" : amount) \(unit.rawValue)")
            Menu {
                Picker("Water unit", selection: Binding { unit } set: { setUnit($0) }) {
                    ForEach(WaterUnits.WaterUnit.allCases, id: \.self) { Text($0.rawValue) }
                }
            } label: { UnitMenuLabel(unit: unit.rawValue) }
                .padding(.vertical, -11)
                .accessibilityLabel("Water unit")
                .accessibilityValue(unit.rawValue)
        }
        .frame(maxWidth: .infinity)
    }

    private var amountMl: Double { WaterUnits.toMl(Double(amount) ?? 0, unit) }

    /// A typed number is kept, because the unit is then being corrected.
    private func setUnit(_ newUnit: WaterUnits.WaterUnit) {
        if isFresh { amount = WaterUnits.formatInUnit(amountMl, newUnit) }
        unit = newUnit
    }

    private func log() {
        let ml = amountMl
        (amount, isFresh) = ("", false)
        Task {
            do {
                try await EntryStore(session: session)?.logWater(ml: ml, date: date)
                logs += 1
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

/// The small unit beside a hero number.
struct UnitMenuLabel: View {
    let unit: String

    var body: some View {
        HStack(spacing: 4) {
            Text(unit)
            Image(systemName: "chevron.up.chevron.down").font(.footnote)
        }
        .font(.title3)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(Color.secondary)
        .fixedSize()
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
