import NoteCalKit
import SwiftUI

@Observable final class EntryPillModel {
    var content: EntryPill.Content
    var sources: [LookupSource] = []
    /// Free width between the food text and the pill.
    var room = 0.0
    /// Position in the note, so the shimmer runs down the lines.
    var row = 0
    init(content: EntryPill.Content) { self.content = content }
}

struct EntryPillView: View {
    let model: EntryPillModel
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown: Bool

    init(model: EntryPillModel, onTap: @escaping () -> Void) {
        (self.model, self.onTap) = (model, onTap)
        // Only a new lookup fades in; values already in the note are there at once.
        _isShown = State(initialValue: model.content != .calculating)
    }

    private static let thinking = "Thinking"
    // A still version of the thinking shimmer, so the value lands in the same tones.
    private static let resolvedStyle = LinearGradient(colors: [Color(.secondaryLabel), Color(.secondaryLabel).opacity(0.7)], startPoint: .leading, endPoint: .trailing)

    private var change: AnyTransition { reduceMotion ? .opacity : AnyTransition(.blurReplace) }

    var body: some View {
        let content = model.content
        ZStack(alignment: .trailing) {
            // Holds the width steady, so nothing shifts sideways when the value replaces the text.
            Text(Self.thinking).capsule(.clear).hidden()
                // An overlay adds no width; a wider pill would make the whole note wrap again.
                .overlay(alignment: .leading) {
                    SourceFan(sources: model.sources, isOpen: model.content == .calculating, room: model.room)
                        .fixedSize()
                        .alignmentGuide(.leading) { $0[.trailing] - 3 }
                }
            if isShown {
                switch content {
                case .calculating:
                    Text(Self.thinking).shimmering(reduceMotion ? nil : 1.6, delay: Double(model.row) * 0.14).capsule(.secondary).transition(change)
                case .queued:
                    Text("queued").capsule(.secondary).transition(change)
                case .calories(let calories):
                    button(calories, Self.resolvedStyle).transition(change)
                case .water(let water):
                    Text(water).capsule(.secondary).transition(change)
                case .failed(let message):
                    button(message, .red).transition(change)
                }
            }
        }
        .font(.subheadline.weight(.medium))
        // Larger pills would leave no room for the note.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .lineLimit(1)
        .fixedSize()
        .transition(.opacity)
        .animation(.smooth(duration: 0.45), value: content)
        .animation(.smooth(duration: 0.45), value: isShown)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: content) { old, new in old == .calculating && new.isResolved }
        .onAppear { isShown = true }
    }

    private func button(_ title: String, _ color: some ShapeStyle) -> some View {
        Button(action: onTap) { Text(title).contentTransition(.opacity).capsule(color) }
            .buttonStyle(.plain)
    }
}

extension EntryPill.Content {
    var isResolved: Bool {
        switch self {
        case .calories, .water: true
        case .calculating, .queued, .failed: false
        }
    }

    var isTappable: Bool {
        switch self {
        case .calories, .failed: true
        case .calculating, .queued, .water: false
        }
    }
}

private extension View {
    func capsule(_ color: some ShapeStyle) -> some View {
        foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
    }
}

extension View {
    /// A soft fade that sweeps across the text once per `period` seconds; nil leaves the text still.
    /// It dims the letters, because a highlight painted over them leaves an outline at their edges.
    func shimmering(_ period: Double?, delay: Double) -> some View {
        mask {
            if let period {
                TimelineView(.animation) { timeline in
                    let x = (timeline.date.timeIntervalSinceReferenceDate - delay).truncatingRemainder(dividingBy: period) / period * 2.2 - 1.1
                    LinearGradient(colors: [.black, .black.opacity(0.3), .black],
                                   startPoint: UnitPoint(x: x, y: 0.5), endPoint: UnitPoint(x: x + 0.8, y: 0.5))
                }
            } else {
                Color.black
            }
        }
    }
}

#Preview {
    VStack(alignment: .trailing) {
        EntryPillView(model: EntryPillModel(content: .calculating)) {}
        EntryPillView(model: EntryPillModel(content: .queued)) {}
        EntryPillView(model: EntryPillModel(content: .calories("120 cal"))) {}
        EntryPillView(model: EntryPillModel(content: .water("250ml"))) {}
        EntryPillView(model: EntryPillModel(content: .failed("upgrade required"))) {}
    }
}
