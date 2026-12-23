import SwiftUI

@Observable final class FoldedLineModel {
    let name: String
    let rowHeight: Double
    /// Pictures of the typed rows, only while the line folds or opens.
    var rows: [UIImage] = []
    var isFolded: Bool

    init(name: String, rowHeight: Double, isFolded: Bool) {
        (self.name, self.rowHeight, self.isFolded) = (name, rowHeight, isFolded)
    }
}

/// The typed rows slide up into the first one and blur away, and the name sharpens in their place.
struct FoldedLineView: View {
    let model: FoldedLineModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isFolded = model.isFolded
        ZStack(alignment: .topLeading) {
            ForEach(Array(model.rows.enumerated()), id: \.offset) { row, image in
                Image(uiImage: image)
                    .blur(radius: isFolded && !reduceMotion ? 6 : 0)
                    .opacity(isFolded ? 0 : 1)
                    .offset(y: isFolded && !reduceMotion ? 0 : Double(row) * model.rowHeight)
                    .animation(isFolded ? .easeInOut(duration: 0.44).delay(row == 0 ? 0.12 : 0) : .easeOut(duration: 0.3), value: isFolded)
            }
            Text(model.name)
                .font(.body)
                .lineLimit(1)
                .fixedSize()
                .blur(radius: isFolded || reduceMotion ? 0 : 7)
                .opacity(isFolded ? 1 : 0)
                .animation(isFolded ? .easeOut(duration: 0.42).delay(0.3) : .easeOut(duration: 0.2), value: isFolded)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The text view already reads out what the user typed.
        .accessibilityHidden(true)
    }

    /// How far the lines below have moved, `seconds` into the change.
    static func heightProgress(after seconds: Double, isFolding: Bool) -> Double {
        let (delay, duration) = isFolding ? (0.16, 0.48) : (0, 0.32)
        let left = 1 - min(max((seconds - delay) / duration, 0), 1)
        return 1 - left * left * left
    }
}
