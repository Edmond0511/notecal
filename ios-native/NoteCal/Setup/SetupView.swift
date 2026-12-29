import NoteCalKit
import SwiftUI

/// Every step of the goal setup, for Settings and for the first run. Needs a `NavigationStack` around it.
struct SetupView: View {
    @Binding var flow: SetupFlow
    let finishTitle: String
    /// Leaves without saving. Nil when there is nowhere to go back to.
    let close: (() -> Void)?
    let finish: () async -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var focus: SetupStep?
    @AccessibilityFocusState private var explanationFocus: Int?
    @State private var loading = SetupLoading.answers
    @State private var answer = 0
    @State private var track = RulerTrack()
    @State private var lastTick = Date.distantPast
    @State private var size = CGSize(width: 402, height: 600)
    @State private var isFinishing = false
    /// The open step of "How we got this".
    @State private var explained: Int?

    var body: some View {
        VStack(spacing: 0) {
            if explained == nil {
                ZStack(alignment: .leading) {
                    Text(flow.step.title ?? " ")
                        .font(.title.bold())
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focus, equals: flow.step)
                        .accessibilityHidden(flow.step == .loading)
                        .dotRoom("title", dim: 0.1)
                        .id(flow.step)
                        .transition(textChange)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 28)
                // Keeps the longest title on one line on a small phone.
                .padding(.trailing, 12)
                .readableWidth()
                .transition(.opacity)
            }
            ZStack {
                ruler
                VStack(spacing: 0) {
                    hero.layoutPriority(1)
                    if flow.step == .target { Spacer(minLength: 0) }
                    caption.layoutPriority(2)
                    if flow.step != .target { Spacer(minLength: 0) }
                    controls
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .safeAreaBar(edge: .bottom) { continueButton }
        .backgroundPreferenceValue(DotRoomKey.self) { rooms in
            dots(rooms)
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            // An empty bar would collapse and move the dots.
            ToolbarItem(placement: .principal) {
                SetupProgressBar(progress: explained.map { Double($0 + 1) / Double(goalSteps.count) } ?? flow.progress).foregroundStyle(Color(.label)).opacity(flow.step == .loading ? 0 : 1)
            }
            if flow.step != .loading { ToolbarItem(placement: .cancellationAction) { backButton } }
            if explained != nil {
                ToolbarItem(placement: .primaryAction) { Button("Close") { explain(nil) } }
            } else if flow.canGoBack, let close {
                ToolbarItem(placement: .primaryAction) { Button("Close", systemImage: "xmark", action: close) }
            }
        }
        .task(id: flow.step) { if flow.step == .loading { await load() } }
        .onChange(of: flow.step) { focus = flow.step }
        .onChange(of: announcement) { if let announcement { AccessibilityNotification.Announcement(announcement).post() } }
        .onChange(of: explained) { if explained == nil { focus = .results } else { explanationFocus = explained } }
        .sensoryFeedback(.selection, trigger: explained)
        .sensoryFeedback(.impact(weight: .light), trigger: flow.step)
        .sensoryFeedback(.impact(weight: .light), trigger: loading)
    }

    private func dots(_ rooms: [DotRoomKey.Item]) -> some View {
        GeometryReader { proxy in
            let area = rooms.last { $0.id == Self.ring }.map { proxy[$0.bounds] }
            DotField(shape: shape, stepIndex: flow.step.rawValue, page: flow.step == .loading ? loading.rawValue : 0, track: track,
                     level: flow.step == .activity ? Double(flow.data.rulerValue(for: .activity)) : 0,
                     rooms: rooms.filter { $0.id != Self.ring }.map { .init(id: $0.id, frame: proxy[$0.bounds].insetBy(dx: $0.inset.width, dy: $0.inset.height), dim: $0.dim) },
                     area: area ?? CGRect(origin: .zero, size: proxy.size), floor: flow.step == .loading ? 0.6 : 0.07)
        }
        .ignoresSafeArea()
    }

    private static let ring = "ring"

    /// The large answer, or the place of the ring.
    private var hero: some View {
        ZStack {
            switch flow.step {
            case .results: ring
            case .loading:
                SetupLoadingWords(number: loadingNumber, title: loadingText, detail: loadingDetail)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .id(loading)
                    .transition(textChange)
            default: SetupHero(step: flow.step, data: $flow.data).id(flow.step).transition(textChange)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: explained == nil ? 150 : explanationHeight, maxHeight: explained != nil ? explanationHeight : min(size.width * (flow.step == .results ? 0.72 : 0.96), 600))
        .geometryGroup()
    }

    @ViewBuilder private var ring: some View {
        if let goals {
            let step = explained.map { goalSteps[$0] }
            ZStack {
                SetupTotal(calories: step?.calories ?? Int(goals.targetKcal), unit: step?.unit ?? "cal a day")
                    .opacity(step?.course == nil ? 1 : 0)
                    // Waits until the dots have left the middle.
                    .animation(step?.course == nil && !reduceMotion ? .easeOut(duration: 0.3).delay(0.45) : .easeOut(duration: 0.18), value: step?.course)
                    .accessibilityHidden(step?.course != nil)
                if let course = step?.course {
                    SetupCourse(course: course).transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.35).delay(0.6)), removal: .opacity.animation(.easeOut(duration: 0.18))))
                }
            }
            .dotRoom(Self.ring, dim: 1)
            .transition(.opacity)
        }
    }

    private var goals: UserGoals? { flow.data.goalsInput.map { GoalsCalculator.calculateGoals($0, now: .now) } }

    private var goalSteps: [GoalStep] { goals.map { flow.data.goalSteps(for: $0, now: .now) } ?? [] }

    /// The same on every step, so the ring never moves. Large text gets more of the page.
    private var explanationHeight: Double { min(size.width * 0.78, size.height * (typeSize.isAccessibilitySize ? 0.3 : size.height < 520 ? 0.42 : 0.46), 400) }

    private var shape: DotShape {
        if let explained { return goalSteps[explained].shape }
        return switch flow.step {
        case .loading: .sea(flow.data.sea(for: loading))
        case .results: goals.map { .ring(protein: $0.targetProtein * 4, fat: $0.targetFat * 9, carbs: $0.targetCarbs * 4) } ?? .sea(.calm)
        default: .sea(flow.data.sea(for: flow.step))
        }
    }

    private var loadingNumber: String? {
        guard let goals else { return nil }
        return switch loading {
        case .answers: nil
        case .rest: "\(Int(goals.bmr))"
        case .week: "\(Int(goals.tdee))"
        case .target: "\(Int(goals.targetKcal))"
        }
    }

    private var loadingText: String {
        switch loading {
        case .answers: "Reading your answers"
        case .rest: "cal burned at rest"
        case .week: "cal with your activity"
        case .target:
            switch flow.data.goal {
            case _ where goals?.isRaisedToMinimum == true: "cal a day"
            case .lose: "cal a day to lose weight"
            case .gain: "cal a day to gain weight"
            default: "cal a day to hold steady"
            }
        }
    }

    private var loadingDetail: String? {
        guard let goals else { return nil }
        return switch loading {
        case .answers: flow.data.answers[answer]
        case .rest: "From your age, sex, height and weight."
        case .week: "You chose \(flow.data.activityTitle)."
        case .target: goals.targetDetail
        }
    }

    private var announcement: String? {
        flow.step == .loading ? [loadingNumber, loadingText, loadingDetail].compactMap(\.self).joined(separator: ", ") : nil
    }

    private func load() async {
        let start = ContinuousClock.now
        while true {
            // Leaves time to hear each number.
            let elapsed = (ContinuousClock.now - start) / .seconds(voiceOver ? 2.2 : 1)
            guard elapsed < SetupLoading.duration else { break }
            let phase = SetupLoading(elapsed: elapsed)
            if phase != loading { withAnimation(change) { loading = phase } }
            let next = min(Int(elapsed / SetupLoading.secondsPerAnswer), flow.data.answers.count - 1)
            if next != answer { withAnimation(change) { answer = next } }
            do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
        }
        move { $0.advance() }
    }

    private var caption: some View {
        ZStack(alignment: .top) {
            switch flow.step {
            case .results:
                if let explained {
                    SetupExplanation(steps: goalSteps, index: explained, focus: $explanationFocus, textChange: textChange, show: explain)
                        .transition(textChange)
                } else if let goals {
                    SetupResults(goals: goals, path: flow.data.goalPath(for: goals, now: .now), isTight: size.height < 560) { explain(0) }
                        .transition(.asymmetric(insertion: .opacity, removal: textChange))
                }
            case .target: SetupPace(data: flow.data).transition(textChange)
            default: EmptyView()
            }
        }
        .frame(maxWidth: .infinity)
        .readableWidth()
    }

    @ViewBuilder private var ruler: some View {
        let step = flow.step
        if let ruler = flow.data.ruler(for: step), let title = step.rulerTitle {
            let value = Binding { flow.data.rulerValue(for: step) } set: {
                // A ruler still gliding while its step fades out must not change the answer.
                if flow.step == step { set($0, for: step) }
            }
            SetupRulerControl(title: title, value: value, ruler: ruler, valueText: flow.data.spokenValue(for: step), moved: { track.move(to: $0, spacing: ruler.spacing, on: step) })
                .id([step.rawValue, flow.data.heightUnit == .metric ? 0 : 1, flow.data.weightUnit == .metric ? 0 : 1])
                .transition(.opacity)
        }
    }

    @ViewBuilder private var controls: some View {
        if flow.step == .target {
            SetupMonths(data: $flow.data).padding(.horizontal, 28).padding(.vertical, 8).readableWidth().transition(.opacity)
        } else if flow.step == .health {
            HealthConnectStep()
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .dotRoom("health", dim: 0.05)
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
                .readableWidth()
                .transition(.opacity)
        }
        ZStack {
            // The ruler behind draws its ticks here.
            Color.clear
            if flow.step == .sex {
                WordChoice(options: [(.female, "Female"), (.male, "Male"), (.other, "Other")], selection: $flow.data.sex).transition(.opacity)
            } else if flow.step == .goal {
                WordChoice(options: [(.lose, "Lose"), (.maintain, "Maintain"), (.gain, "Gain")], selection: $flow.data.goal).transition(.opacity)
            }
        }
        .padding(.horizontal, 22)
        .frame(height: [.health, .loading, .results].contains(flow.step) ? 0 : 60)
        .readableWidth()
        .allowsHitTesting(flow.step == .sex || flow.step == .goal)
    }

    private var continueButton: some View {
        Button {
            if flow.step == .results { save() } else { move { $0.advance() } }
        } label: {
            Text(flow.step == .results ? finishTitle : "Continue").font(.headline).frame(maxWidth: .infinity, minHeight: 34)
        }
        .mainActionStyle()
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .disabled(!flow.canAdvance || isFinishing || flow.step == .loading)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .readableWidth()
        // Keeps its space while loading, so the dots stay where they are.
        .opacity(flow.step == .loading ? 0 : 1)
        .accessibilityHidden(flow.step == .loading)
    }

    @ViewBuilder private var backButton: some View {
        if let explained {
            Button("Back", systemImage: "chevron.backward") { explain(explained == 0 ? nil : explained - 1) }
        } else if flow.canGoBack {
            Button("Back", systemImage: "chevron.backward") { move { $0.goBack() } }
        } else if let close {
            Button("Close", systemImage: "xmark", action: close)
        }
    }

    private var change: Animation { reduceMotion ? .easeInOut(duration: 0.25) : .smooth(duration: 0.45) }
    private var textChange: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: AnyTransition(.blurReplace).animation(.smooth(duration: 0.35).delay(0.12)),
                                              removal: AnyTransition(.blurReplace).animation(.easeOut(duration: 0.18)))
    }

    /// Digits roll only when there is time to see it. During a fast drag they just count.
    private func set(_ value: Int, for step: SetupStep) {
        let isSlow = Date.now.timeIntervalSince(lastTick) > 0.17
        lastTick = .now
        withAnimation(step == .activity ? .smooth(duration: 0.3) : isSlow && !reduceMotion ? .easeOut(duration: 0.22) : nil) { flow.data.setRulerValue(value, for: step) }
    }

    private func move(_ change: (inout SetupFlow) -> Void) {
        withAnimation(self.change) { change(&flow) }
    }

    private func explain(_ step: Int?) {
        withAnimation(change) { explained = step }
    }

    private func save() {
        isFinishing = true
        Task {
            await finish()
            isFinishing = false
        }
    }
}

private extension SetupStep {
    var title: String? {
        switch self {
        case .sex: "What's your sex?"
        case .age: "How old are you?"
        case .height: "How tall are you?"
        case .weight: "What do you weigh?"
        case .activity: "How active are you?"
        case .goal: "What's your goal?"
        case .target: "What's your goal weight?"
        case .health: "Connect Apple Health?"
        case .results: "Your daily plan"
        case .loading: nil
        }
    }

    var rulerTitle: String? {
        switch self {
        case .age: "Age"
        case .height: "Height"
        case .weight: "Weight"
        case .activity: "Activity level"
        case .target: "Target weight"
        case .sex, .goal, .health, .loading, .results: nil
        }
    }
}
