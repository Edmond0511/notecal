import NoteCalKit
import SwiftData
import SwiftUI

struct GoalsPopupView: View {
    let date: DayKey
    @Query private var entries: [FoodEntryRecord]
    @Query private var goals: [GoalsRecord]
    @State private var showsSettings = false

    init(date: DayKey) {
        self.date = date
        _entries = Query(filter: #Predicate { $0.date == date })
    }

    var body: some View {
        NavigationStack {
            Group {
                if let goals = goals.first?.value {
                    ScrollView {
                        progress(DailyTotals.compute(for: date, entries: entries.map(\.value)), goals).padding()
                    }
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) { Button("Edit", systemImage: "pencil") { showsSettings = true } }
                    }
                } else {
                    ContentUnavailableView {
                        Label("Set your nutrition goals", systemImage: "target")
                    } description: {
                        Text("Track your progress with personalized daily targets")
                    } actions: {
                        Button("Get Started") { showsSettings = true }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    }
                }
            }
            .navigationTitle("Daily Progress")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.impact(weight: .light), trigger: showsSettings)
        .sheet(isPresented: $showsSettings) { SettingsView(opening: goals.isEmpty ? .goalsSetup : .nutritionTargets) }
    }

    private func progress(_ totals: Macros, _ goals: UserGoals) -> some View {
        let manual = goals.manualTargets
        return VStack(spacing: 12) {
            calories(totals.kcal, target: manual?.kcal ?? goals.targetKcal)
            HStack(spacing: 10) {
                macro("Protein", totals.protein, manual?.protein ?? goals.targetProtein, "fish.fill", .onboardingProtein)
                macro("Fat", totals.fat, manual?.fat ?? goals.targetFat, "drop.fill", .onboardingFat)
                macro("Carbs", totals.carbs, manual?.carbs ?? goals.targetCarbs, "leaf.fill", .onboardingCarbs)
            }
            if let manual, [manual.fiber, manual.sugar, manual.sodium, manual.potassium, manual.water].contains(where: { $0 != nil }) {
                VStack(spacing: 14) {
                    micro("Fiber", totals.fiber, manual.fiber, "g", Color(red: 176 / 255, green: 140 / 255, blue: 90 / 255))
                    micro("Sugar", totals.sugar, manual.sugar, "g", Color(red: 212 / 255, green: 104 / 255, blue: 126 / 255))
                    micro("Sodium", totals.sodium, manual.sodium, "mg", Color(red: 104 / 255, green: 152 / 255, blue: 190 / 255))
                    micro("Potassium", totals.potassium, manual.potassium, "mg", Color(red: 114 / 255, green: 168 / 255, blue: 104 / 255))
                    micro("Water", totals.water, manual.water, nil, .water)
                }
                .padding()
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))
            }
        }
    }

    private func calories(_ current: Double, target: Double) -> some View {
        HStack(spacing: 20) {
            ProgressRing(value: current, target: target, lineWidth: 12, color: .onboardingCalories)
                .frame(width: 130, height: 130)
                .overlay {
                    VStack(spacing: 0) {
                        Text(text(current)).font(.system(size: 32, weight: .bold)).foregroundStyle(Color.onboardingCalories)
                        Text("cal").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(width: 96)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("\(Text(text(current)).foregroundStyle(Color.onboardingCalories)) / \(text(target)) cal").font(.headline)
                Text(current > target ? "\(text(current - target)) over" : "\(text(target - current)) remaining")
                    .font(.subheadline)
                    .foregroundStyle(current > target ? .red : .secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding()
        .background(Color.onboardingCalories.opacity(0.12), in: .rect(cornerRadius: 20))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "flame.fill").foregroundStyle(Color.onboardingCalories).padding(12).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func macro(_ title: String, _ current: Double, _ target: Double, _ symbol: String, _ color: Color) -> some View {
        VStack(spacing: 6) {
            ProgressRing(value: current, target: target, lineWidth: 6, color: color)
                .frame(width: 64, height: 64)
                .overlay { Image(systemName: symbol).foregroundStyle(color) }
                .accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(color)
            Text("\(text(current, 4))g / \(text(target, 4))g").font(.caption).foregroundStyle(current > target ? .red : .secondary)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .padding(.horizontal, 6)
        .background(color.opacity(0.12), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    /// `unit` is nil for water, which picks ml or L by amount.
    @ViewBuilder private func micro(_ title: String, _ current: Double?, _ target: Double?, _ unit: String?, _ color: Color) -> some View {
        if let target {
            let current = current ?? 0
            let amount = { (value: Double) in unit.map { text(value) + $0 } ?? NumberFormat.formatWater(value).text }
            ProgressView(value: ProgressRing.fraction(current, of: target)) {
                HStack {
                    Text(title)
                    Spacer()
                    Text("\(amount(current)) / \(amount(target))").monospacedDigit().foregroundStyle(current > target ? .red : .secondary)
                }
                .font(.subheadline)
            }
            .tint(color)
        }
    }

    private func text(_ value: Double, _ maxDigits: Int = 5) -> String { NumberFormat.truncateNumber(value, maxDigits: maxDigits) }
}

struct ProgressRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Double
    let target: Double
    let lineWidth: Double
    let color: Color
    @State private var shown = 0.0

    static func fraction(_ value: Double, of target: Double) -> Double { target > 0 ? min(max(value / target, 0), 1) : 0 }

    var body: some View {
        Circle()
            .stroke(color.opacity(0.2), lineWidth: lineWidth)
            .overlay {
                // The round cap would draw a dot at zero.
                if shown > 0 {
                    Circle()
                        .trim(from: 0, to: shown)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .padding(lineWidth / 2)
            .onChange(of: Self.fraction(value, of: target), initial: true) { _, fraction in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.8)) { shown = fraction }
            }
    }
}

extension Color {
    static let water = Color(red: 90 / 255, green: 173 / 255, blue: 224 / 255)
}

extension NumberFormat.Water {
    var text: String { value + unit.rawValue }
}

#Preview {
    GoalsPopupView(date: DayKeys.key(for: .now)).modelContainer(for: [FoodEntryRecord.self, GoalsRecord.self], inMemory: true)
}
