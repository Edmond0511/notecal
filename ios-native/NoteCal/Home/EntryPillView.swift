import NoteCalKit
import SwiftUI

struct EntryPillView: View {
    let content: EntryPill.Content
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            switch content {
            case .calculating:
                Text("Calculating").shimmering(reduceMotion ? nil : 1.6).capsule(.secondary).transition(.blurReplace)
            case .queued:
                Text("queued").capsule(.secondary).transition(.blurReplace)
            case .resolved(let calories, let water):
                if let water { Text(water).capsule(.primary) }
                if let calories { button(calories, .onboardingCalories, value: Double(calories.prefix { $0.isNumber || $0 == "." })).transition(.blurReplace) }
            case .failed(let message):
                button(message, .red)
            }
        }
        .font(.caption.weight(.medium))
        .lineLimit(1)
        .fixedSize()
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.3), value: content)
    }

    private func button(_ title: String, _ color: Color, value: Double? = nil) -> some View {
        Button(action: onTap) {
            Text(title)
                .contentTransition(reduceMotion || value == nil ? .opacity : .numericText(value: value ?? 0))
                .capsule(color)
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    func capsule(_ color: Color) -> some View {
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
        EntryPillView(content: .calculating) {}
        EntryPillView(content: .queued) {}
        EntryPillView(content: .resolved(calories: "120 cal", water: "250ml")) {}
        EntryPillView(content: .failed("upgrade required")) {}
    }
}
