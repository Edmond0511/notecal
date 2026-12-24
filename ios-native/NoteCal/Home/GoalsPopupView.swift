import NoteCalKit
import SwiftData
import SwiftUI

struct GoalsPopupView: View {
    @Environment(\.dismiss) private var dismiss
    let date: DayKey
    @Query private var entries: [FoodEntryRecord]
    @Query private var goals: [GoalsRecord]
    @State private var showsSettings = false
    @State private var height = 280.0

    init(date: DayKey) {
        self.date = date
        _entries = Query(filter: #Predicate { $0.date == date })
    }

    var body: some View {
        NavigationStack {
            Group {
                if let goals = goals.first?.value {
                    ScrollView {
                        GoalsProgress(totals: DailyTotals.compute(for: date, entries: entries.map(\.value)), goals: goals)
                            .padding(.horizontal)
                            .padding(.top, 8)
                            .padding(.bottom, 16)
                            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) { glassButton("Edit", "pencil") { showsSettings = true } }
                            .sharedBackgroundVisibility(.hidden)
                    }
                } else {
                    ContentUnavailableView {
                        Label("Set your nutrition goals", systemImage: "target")
                    } description: {
                        Text("Track your progress with personalized daily targets")
                    } actions: {
                        Button("Get Started") { showsSettings = true }.buttonStyle(.glassProminent).buttonBorderShape(.capsule)
                    }
                }
            }
            .navigationTitle("Daily Progress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { glassButton("Close", "xmark") { dismiss() } }
                    .sharedBackgroundVisibility(.hidden)
            }
        }
        // The title bar is 76 points tall.
        .presentationDetents(goals.isEmpty ? [.medium] : [.height(height + 76)])
        .presentationBackground(Color(.systemGroupedBackground))
        .sensoryFeedback(.impact(weight: .light), trigger: showsSettings)
        .sheet(isPresented: $showsSettings) { SettingsView(opening: goals.isEmpty ? .goalsSetup : .nutritionTargets) }
    }

    /// The toolbar's own glass turns flat grey in a sheet this short.
    private func glassButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.title3)
            .frame(width: 44, height: 44)
            .contentShape(.circle)
            .glassEffect(.regular.tint(.white.opacity(0.7)).interactive(), in: .circle)
            .buttonStyle(.plain)
    }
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

extension NumberFormat.Water {
    var text: String { value + unit.rawValue }
}

#Preview {
    GoalsPopupView(date: DayKeys.key(for: .now)).modelContainer(for: [FoodEntryRecord.self, GoalsRecord.self], inMemory: true)
}
