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
                ProgressView().controlSize(.mini).capsule(.primary).accessibilityLabel("calculating")
            case .queued:
                Text("queued").capsule(.secondary)
            case .resolved(let calories, let water):
                if let water { Text(water).capsule(.primary) }
                if let calories { button(calories, .primary, value: Double(calories.prefix { $0.isNumber || $0 == "." })) }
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
            .overlay { Capsule().strokeBorder(color.opacity(0.35), lineWidth: 1) }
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
