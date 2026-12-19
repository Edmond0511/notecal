import NoteCalKit
import SwiftUI

struct ReadyStep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    var body: some View {
        VStack(spacing: 32) {
            Image(systemName: "checkmark")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 96, height: 96)
                .background(Color.onboardingAccent, in: .circle)
                .padding(24)
                .background(Color.onboardingAccent.opacity(0.12), in: .circle)
                .accessibilityHidden(true)
                .modifier(Entrance(isShown: isShown || reduceMotion, delay: 0.04))
            VStack(spacing: 12) {
                Text("That's Everything.").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("We have everything we need. Tap continue and we'll calculate your personalized goals.").foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .modifier(Entrance(isShown: isShown || reduceMotion, delay: 0.22))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
        .onAppear { isShown = true }
    }

    private struct Entrance: ViewModifier {
        let isShown: Bool
        let delay: Double

        func body(content: Content) -> some View {
            content
                .opacity(isShown ? 1 : 0)
                .scaleEffect(isShown ? 1 : 0.96)
                .offset(y: isShown ? 0 : 8)
                .animation(.spring(duration: 0.52, bounce: 0.3).delay(delay), value: isShown)
        }
    }
}

struct GeneratingStep: View {
    private static let finalPause = 0.5

    let goals: UserGoals
    let onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    var body: some View {
        TimelineView(.periodic(from: start, by: 0.08)) { context in
            let progress = GeneratingProgress(elapsed: context.date.timeIntervalSince(start))
            VStack(alignment: .leading, spacing: 40) {
                hero(progress.percent)
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(GeneratingPhase.allCases, id: \.self) { row($0, progress) }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: progress.phase)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: progress.isDone)
            }
            .sensoryFeedback(.selection, trigger: progress.phase)
            .sensoryFeedback(.success, trigger: progress.isDone)
        }
        .task {
            do { try await Task.sleep(for: .seconds(GeneratingProgress.duration + Self.finalPause)) } catch { return }
            onComplete()
        }
    }

    private func hero(_ percent: Int) -> some View {
        VStack(spacing: 12) {
            Text("\(percent)%").font(.system(size: 64, weight: .bold)).monospacedDigit()
            Text("We're setting\neverything up for you").font(.title2.weight(.semibold)).multilineTextAlignment(.center)
            Capsule()
                .fill(Color(.systemGray5))
                .overlay {
                    LinearGradient(colors: [.red, .onboardingCalories, .onboardingFat], startPoint: .leading, endPoint: .trailing)
                        .mask(alignment: .leading) {
                            Rectangle().scaleEffect(x: Double(percent) / 100, anchor: .leading)
                        }
                }
                .clipShape(.capsule)
                .frame(height: 8)
                .animation(reduceMotion ? nil : .linear(duration: 0.18), value: percent)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func row(_ phase: GeneratingPhase, _ progress: GeneratingProgress) -> some View {
        let state = progress.state(of: phase), (title, value, color) = content(phase)
        return HStack(alignment: .top, spacing: 14) {
            Group {
                switch state {
                case .pending: Image(systemName: "circle").foregroundStyle(.tertiary)
                case .active: ProgressView().tint(color)
                case .done: Image(systemName: "checkmark.circle.fill")
                }
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.headline).foregroundStyle(state == .pending ? .tertiary : .primary)
                    Spacer()
                    if state == .done { Text(value).font(.headline).monospacedDigit().foregroundStyle(color) }
                }
                // Always laid out, so the rows below do not jump.
                Text(state == .active ? progress.message : " ").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func content(_ phase: GeneratingPhase) -> (title: String, value: String, color: Color) {
        switch phase {
        case .calories: ("Calories", "\(number(goals.targetKcal)) cal", .onboardingCalories)
        case .carbs: ("Carbs", "\(number(goals.targetCarbs)) g", .onboardingCarbs)
        case .protein: ("Protein", "\(number(goals.targetProtein)) g", .onboardingProtein)
        case .fats: ("Fats", "\(number(goals.targetFat)) g", .onboardingFat)
        case .metabolism: ("Metabolism", "\(number(goals.bmr)) → \(number(goals.tdee)) cal", .onboardingAccent)
        }
    }

    private func number(_ value: Double) -> String { value.formatted(.number.locale(Locale(identifier: "en_US"))) }
}
