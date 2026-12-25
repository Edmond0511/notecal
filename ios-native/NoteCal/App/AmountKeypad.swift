import SwiftUI

/// Used instead of the system keyboard, which moves a short sheet a second time while it opens.
struct AmountKeypad: View {
    @Binding var text: String
    /// True until a key is pressed, so that typing replaces the shown amount.
    @Binding var isFresh: Bool
    var rowHeight = 58.0
    @State private var taps = 0

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 0) {
            ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0"], id: \.self) { key in
                keyButton { press(key) } label: { Text(key) }
            }
            keyButton { delete() } label: { Image(systemName: "delete.left").accessibilityLabel("Delete") }
        }
        .sensoryFeedback(.selection, trigger: taps)
    }

    private func keyButton(_ action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button {
            action()
            taps += 1
        } label: {
            label().font(.title2.weight(.medium)).frame(maxWidth: .infinity, minHeight: rowHeight).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func press(_ key: String) {
        let old = isFresh || text == "0" && key != "." ? "" : text
        guard old.count < 6, key != "." || !old.contains(".") else { return }
        (text, isFresh) = (key == "." && old.isEmpty ? "0." : old + key, false)
    }

    private func delete() { (text, isFresh) = (String(text.dropLast()), false) }
}

#Preview {
    @Previewable @State var text = "250"
    @Previewable @State var isFresh = true
    VStack {
        Text(text)
        AmountKeypad(text: $text, isFresh: $isFresh)
    }
}
