import NoteCalKit
import SwiftUI

@Observable final class EntryPillModel {
    var content: EntryPill.Content
    init(content: EntryPill.Content) { self.content = content }
}

struct EntryPillView: View {
    let model: EntryPillModel
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // A still version of the calculating shimmer, so the value lands in the same tones.
    private static let resolvedStyle = LinearGradient(colors: [Color(.label).opacity(0.85), Color(.secondaryLabel)], startPoint: .leading, endPoint: .trailing)

    private var arrival: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 0.7).combined(with: .opacity), removal: .opacity)
    }

    var body: some View {
        let content = model.content
        // Trailing, so a state fading out stays pinned to the right edge while the pill shrinks to the new one.
        ZStack(alignment: .trailing) {
            switch content {
            case .calculating:
                Text("Calculating").shimmering(reduceMotion ? nil : 1.6).capsule(.secondary).transition(.blurReplace)
            case .queued:
                Text("queued").capsule(.secondary).transition(arrival)
            case .resolved(let calories, let water):
                HStack(spacing: 4) {
                    if let water { Text(water).capsule(.secondary) }
                    if let calories { button(calories, Self.resolvedStyle, value: Double(calories.prefix { $0.isNumber || $0 == "." })) }
                }
                .fontWeight(.semibold)
                .transition(arrival)
            case .failed(let message):
                button(message, .red).transition(arrival)
            }
        }
        .font(.body.weight(.medium))
        .lineLimit(1)
        .fixedSize()
        .transition(.opacity)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.35), value: content)
    }

    private func button(_ title: String, _ color: some ShapeStyle, value: Double? = nil) -> some View {
        Button(action: onTap) {
            Text(title)
                .contentTransition(reduceMotion || value == nil ? .opacity : .numericText(value: value ?? 0))
                .capsule(color)
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    func capsule(_ color: some ShapeStyle) -> some View {
        foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
    }

    /// A light band that sweeps across the text once per `period` seconds; nil leaves the text still.
    func shimmering(_ period: Double?) -> some View {
        overlay {
            if let period {
                TimelineView(.animation) { timeline in
                    let x = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period * 2.2 - 1.1
                    LinearGradient(colors: [.clear, .white.opacity(0.9), .clear],
                                   startPoint: UnitPoint(x: x, y: 0.5), endPoint: UnitPoint(x: x + 0.8, y: 0.5))
                }
                .mask(self)
                .allowsHitTesting(false)
            }
        }
    }
}

#Preview {
    VStack(alignment: .trailing) {
        EntryPillView(model: EntryPillModel(content: .calculating)) {}
        EntryPillView(model: EntryPillModel(content: .queued)) {}
        EntryPillView(model: EntryPillModel(content: .resolved(calories: "120 cal", water: "250ml"))) {}
        EntryPillView(model: EntryPillModel(content: .failed("upgrade required"))) {}
    }
}
