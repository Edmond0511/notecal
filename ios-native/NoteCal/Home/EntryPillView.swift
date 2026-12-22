import NoteCalKit
import SwiftUI

@Observable final class EntryPillModel {
    var content: EntryPill.Content
    /// Set when a value arrives while the pill is on screen; values already there when a day opens appear still.
    var countsUp = false
    init(content: EntryPill.Content) { self.content = content }

    func update(to new: EntryPill.Content) {
        if case .resolved = new { countsUp = !content.isResolved } else { countsUp = false }
        content = new
    }
}

private extension EntryPill.Content {
    var isResolved: Bool { if case .resolved = self { true } else { false } }
}

struct EntryPillView: View {
    let model: EntryPillModel
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // A still version of the calculating shimmer, so the value lands in the same tones.
    private static let resolvedStyle = LinearGradient(colors: [Color(.secondaryLabel), Color(.secondaryLabel).opacity(0.7)], startPoint: .leading, endPoint: .trailing)

    private var arrival: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .scale(scale: 0.7).combined(with: .opacity), removal: .opacity)
    }

    var body: some View {
        let content = model.content
        // Trailing, so a state fading out stays pinned to the right edge while the pill shrinks to the new one.
        ZStack(alignment: .trailing) {
            switch content {
            case .calculating:
                Capsule()
                    .fill(.quaternary)
                    .frame(width: 64, height: 12)
                    .shimmering(reduceMotion ? nil : 1.6)
                    .padding(.horizontal, 6)
                    .transition(.blurReplace)
                    .accessibilityElement()
                    .accessibilityLabel("calculating")
            case .queued:
                Text("queued").capsule(.secondary).transition(arrival)
            case .resolved(let calories, let water):
                HStack(spacing: 4) {
                    if let water { Text(water).capsule(.secondary) }
                    if let calories {
                        Button(action: onTap) {
                            CountingText(title: calories, countsUp: model.countsUp && !reduceMotion).capsule(Self.resolvedStyle)
                        }
                        .buttonStyle(.plain)
                    }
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

    private func button(_ title: String, _ color: some ShapeStyle) -> some View {
        Button(action: onTap) { Text(title).contentTransition(.opacity).capsule(color) }
            .buttonStyle(.plain)
    }
}

/// Rolls the number up from zero once on appear, then follows later edits with the same rolling digits.
private struct CountingText: View {
    let title: String
    let countsUp: Bool
    @State private var shown: String?

    private var digits: Substring { title.prefix { $0.isNumber || $0 == "." } }

    var body: some View {
        let text = shown ?? title
        Text(text)
            .contentTransition(.numericText(value: Double(text.prefix { $0.isNumber || $0 == "." }) ?? 0))
            .onAppear {
                guard countsUp, !digits.isEmpty else { return }
                shown = "0" + title.dropFirst(digits.count)
                withAnimation(.smooth(duration: 0.7).delay(0.1)) { shown = nil }
            }
            .animation(.smooth(duration: 0.4), value: title)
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
