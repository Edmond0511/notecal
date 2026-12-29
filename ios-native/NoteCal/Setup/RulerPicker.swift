import NoteCalKit
import SwiftUI

/// Where the ruler is right now, between ticks too. The water reads it every frame, so the views need no update.
final class RulerTrack {
    private(set) var step: SetupStep?
    private(set) var offset = 0.0
    private(set) var level = 0.0

    func move(to offset: Double, spacing: Double, on step: SetupStep) {
        (self.step, self.offset, level) = (step, offset, offset / spacing)
    }
}

/// Fills the height it is given, so the drag area can be taller than the ticks at its bottom edge.
struct RulerPicker: View {
    let label: String
    @Binding var value: Int
    let ruler: SetupRuler
    let valueText: String
    let moved: (Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: ScrollPosition
    @State private var offset: Double?
    @State private var phase = ScrollPhase.idle
    /// The last value set from here, so only changes from outside make the ticks glide.
    @State private var ownValue: Int?

    init(label: String, value: Binding<Int>, ruler: SetupRuler, valueText: String, moved: @escaping (Double) -> Void = { _ in }) {
        (self.label, self.ruler, self.valueText, self.moved) = (label, ruler, valueText, moved)
        _value = value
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
        .onScrollGeometryChange(for: Double.self) { $0.contentOffset.x } action: { _, new in move(to: new) }
        .onScrollPhaseChange { _, new in
            phase = new
            if new == .idle { settle() }
        }
        .overlay(alignment: .bottom) { ticks }
        .frame(minHeight: 50)
        .onChange(of: value) { if value != ownValue { glide() } }
        .onChange(of: ruler) { glide() }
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

    private func move(to new: Double) {
        offset = new
        // The bounce past either end moves the ticks but not the water.
        moved(min(max(new, 0), travel))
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
    if let ruler = OnboardingData().ruler(for: .age) {
        VStack {
            Text("\(age)").font(.largeTitle.bold()).monospacedDigit()
            RulerPicker(label: "Age", value: $age, ruler: ruler, valueText: "\(age) years old").frame(height: 200)
            Button("40") { age = 40 }
        }
    }
}
