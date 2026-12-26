import NoteCalKit
import SwiftUI

/// Fills the height it is given, so the drag area can be taller than the ticks at its bottom edge.
struct RulerPicker: View {
    let label: String
    @Binding var value: Int
    let ruler: SetupRuler
    let valueText: String
    @Binding var tilt: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: ScrollPosition
    @State private var offset: Double?
    @State private var phase = ScrollPhase.idle
    @State private var lastMove = ContinuousClock.now
    /// The last value set from here, so only changes from outside make the ticks glide.
    @State private var ownValue: Int?

    init(label: String, value: Binding<Int>, ruler: SetupRuler, valueText: String, tilt: Binding<Double>) {
        (self.label, self.ruler, self.valueText) = (label, ruler, valueText)
        (_value, _tilt) = (value, tilt)
        _position = State(initialValue: ScrollPosition(x: Self.offset(of: value.wrappedValue, on: ruler)))
    }

    var body: some View {
        ScrollView(.horizontal) {
            Color.clear.containerRelativeFrame(.horizontal) { width, _ in width + travel }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.always, axes: .horizontal)
        .scrollPosition($position)
        .scrollTargetBehavior(TickSnapping(spacing: ruler.spacing))
        .onScrollGeometryChange(for: Double.self) { $0.contentOffset.x } action: { old, new in moved(from: old, to: new) }
        .onScrollPhaseChange { _, new in
            phase = new
            if new == .idle { settle() }
        }
        .overlay(alignment: .bottom) { ticks }
        .frame(minHeight: 50)
        // Leaving mid-move cancels the task below, which would leave the dots tilted.
        .onDisappear { (tilt, phase) = (0, .idle) }
        .onChange(of: value) { if value != ownValue { glide() } }
        .onChange(of: ruler) { glide() }
        // A finger holding still sends no scroll events, so the tilt runs out on its own.
        .task(id: offset) {
            try? await Task.sleep(for: .milliseconds(60))
            if !Task.isCancelled { tilt = 0 }
        }
        .sensoryFeedback(trigger: value) { isDragged ? .selection : nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = clamped(value + 1)
            case .decrement: value = clamped(value - 1)
            @unknown default: break
            }
        }
    }

    private var travel: Double { Double(ruler.range.count - 1) * ruler.spacing }
    private var restingOffset: Double { Self.offset(of: value, on: ruler) }
    private var isDragged: Bool { phase == .interacting || phase == .decelerating }

    private var ticks: some View {
        Canvas { context, size in
            let first = Double(ruler.range.lowerBound), shown = first + (offset ?? restingOffset) / ruler.spacing
            let reach = size.width / 2 / ruler.spacing + 1
            var minor = Path(), major = Path(), center = Path()
            for tick in ruler.range where abs(Double(tick) - shown) < reach {
                let x = size.width / 2 + (Double(tick) - shown) * ruler.spacing
                if tick.isMultiple(of: ruler.majorEvery) { major.addTick(x: x, length: 32, in: size) } else { minor.addTick(x: x, length: 16, in: size) }
            }
            center.addTick(x: size.width / 2, length: 44, in: size)
            context.stroke(minor, with: .style(.primary.opacity(0.5)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            context.stroke(major, with: .style(.primary), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            context.stroke(center, with: .style(.primary), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        }
        .frame(height: 50)
        .allowsHitTesting(false)
    }

    private func moved(from old: Double, to new: Double) {
        let now = ContinuousClock.now, seconds = (now - lastMove) / .seconds(1)
        (offset, lastMove) = (new, now)
        guard phase != .idle, seconds > 0 else { return }
        // The bounce past either end moves the ticks but not the value.
        let distance = min(max(new, 0), travel) - min(max(old, 0), travel)
        tilt = min(max(distance / ruler.spacing / seconds * 0.01, -0.5), 0.5)
        guard isDragged else { return }
        let tick = clamped(ruler.range.lowerBound + Int((new / ruler.spacing).rounded()))
        if tick != value { (ownValue, value) = (tick, tick) }
    }

    private func glide() {
        ownValue = nil
        phase = reduceMotion ? .idle : .animating
        // In the same update, a new ruler would still snap to the old spacing.
        Task { withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { position.scrollTo(x: restingOffset) } }
    }

    /// A touch can stop a glide between two ticks.
    private func settle() {
        tilt = 0
        if let offset, abs(offset - restingOffset) > 0.5 { glide() }
    }

    private func clamped(_ tick: Int) -> Int { Self.clamped(tick, to: ruler) }

    private static func clamped(_ tick: Int, to ruler: SetupRuler) -> Int { min(max(tick, ruler.range.lowerBound), ruler.range.upperBound) }

    private static func offset(of value: Int, on ruler: SetupRuler) -> Double { Double(clamped(value, to: ruler) - ruler.range.lowerBound) * ruler.spacing }
}

private struct TickSnapping: ScrollTargetBehavior {
    let spacing: Double

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.x = (target.rect.origin.x / spacing).rounded() * spacing
    }
}

private extension Path {
    mutating func addTick(x: Double, length: Double, in size: CGSize) {
        move(to: CGPoint(x: x, y: (size.height - length) / 2))
        addLine(to: CGPoint(x: x, y: (size.height + length) / 2))
    }
}

#Preview {
    @Previewable @State var age = 28
    @Previewable @State var tilt = 0.0
    if let ruler = OnboardingData().ruler(for: .age) {
        VStack {
            Text("\(age)").font(.largeTitle.bold()).monospacedDigit().rotationEffect(.radians(tilt))
            RulerPicker(label: "Age", value: $age, ruler: ruler, valueText: "\(age) years old", tilt: $tilt).frame(height: 200)
            Button("40") { age = 40 }
        }
    }
}
