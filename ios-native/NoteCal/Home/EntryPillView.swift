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
                case .failed:
                    retryButton.transition(change)
                case .blocked(let label):
                    upgradeButton(label).transition(change)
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

    /// As wide as the hidden text, which would otherwise swallow the taps beside the arrow.
    private var retryButton: some View {
        Button(action: onTap) {
            Text(Self.thinking).hidden()
                .overlay(alignment: .trailing) { Image(systemName: "arrow.clockwise") }
                .capsule(.red)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Try again")
    }

    private func upgradeButton(_ title: String) -> some View {
        Button(action: onTap) {
            Text(title).fontWeight(.semibold).capsule(.white)
                .background(LinearGradient(gradient: ProBadge.gradient, startPoint: .topLeading, endPoint: .bottomTrailing), in: .capsule)
        }
        .buttonStyle(.plain)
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
        case .calculating, .queued, .failed, .blocked: false
        }
    }

    var isTappable: Bool {
        switch self {
        case .calories, .failed, .blocked: true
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

#Preview {
    VStack(alignment: .trailing) {
        EntryPillView(model: EntryPillModel(content: .calculating)) {}
        EntryPillView(model: EntryPillModel(content: .queued)) {}
        EntryPillView(model: EntryPillModel(content: .calories("120 cal"))) {}
        EntryPillView(model: EntryPillModel(content: .water("250ml"))) {}
        EntryPillView(model: EntryPillModel(content: .failed)) {}
        EntryPillView(model: EntryPillModel(content: .blocked("Upgrade"))) {}
    }
}
