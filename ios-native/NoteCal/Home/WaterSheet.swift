import NoteCalKit
import SwiftData
import SwiftUI

struct WaterSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let date: DayKey
    @Query private var entries: [FoodEntryRecord]
    @Query private var goals: [GoalsRecord]
    @State private var amount = ""
    @State private var unit: WaterUnits.WaterUnit
    @State private var errorMessage: String?
    @State private var presetTaps = 0
    @State private var logs = 0
    @FocusState private var isFocused: Bool

    init(date: DayKey, unit: WaterUnits.WaterUnit) {
        self.date = date
        _unit = State(initialValue: unit)
        _entries = Query(filter: #Predicate { $0.date == date })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    ring
                    input
                    presets
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Log Water")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
            }
            .safeAreaBar(edge: .bottom) {
                Button(action: log) { Text("Log Water").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(amountMl <= 0)
                    .padding()
            }
        }
        .weightErrorAlert($errorMessage)
        .sensoryFeedback(.impact(weight: .light), trigger: presetTaps)
        .sensoryFeedback(.success, trigger: logs)
    }

    private var ring: some View {
        let current = DailyTotals.compute(for: date, entries: entries.map(\.value)).water ?? 0
        let target = goals.first?.manualTargets?.water ?? (goals.first?.sex == .female ? 2700 : 3700)
        let (shown, goal) = (NumberFormat.formatWater(current), NumberFormat.formatWater(target))
        return ProgressRing(value: current, target: target, lineWidth: 14, color: .primary)
            .frame(width: 200, height: 200)
            .overlay {
                VStack(spacing: 2) {
                    Text(shown.unit == goal.unit ? "\(shown.value) / \(goal.value)" : "\(shown.text) / \(goal.text)")
                        .font(.title2.bold())
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if shown.unit == goal.unit { Text(goal.unit.rawValue).font(.subheadline).foregroundStyle(.secondary) }
                }
                .frame(width: 150)
            }
            .accessibilityElement(children: .combine)
    }

    private var input: some View {
        VStack(spacing: 4) {
            TextField("0", text: $amount)
                .font(.system(size: 44, weight: .bold))
                .multilineTextAlignment(.center)
                .keyboardType(.decimalPad)
                .focused($isFocused)
                .onChange(of: amount) { _, text in amount = WeightFormat.cleanInput(text) }
                .accessibilityLabel("Amount")
            Picker("Select unit", selection: $unit) {
                ForEach(WaterUnits.WaterUnit.allCases, id: \.self) { Text($0.rawValue) }
            }
        }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quick Add").font(.headline).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
                ForEach(WaterUnits.presets) { preset in
                    let value = WaterUnits.formatInUnit(preset.amountMl, unit)
                    Button {
                        presetTaps += 1
                        amount = value
                    } label: {
                        VStack(spacing: 4) {
                            Text(preset.label).font(.subheadline.weight(.semibold))
                            Text(value + unit.rawValue).font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var amountMl: Double { WaterUnits.toMl(Double(amount) ?? 0, unit) }

    private func log() {
        let ml = amountMl
        amount = ""
        isFocused = false
        Task {
            do {
                try await EntryStore(session: session)?.logWater(ml: ml, date: date)
                logs += 1
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
