import SwiftUI

@Observable final class FoldedLineModel {
    let name: String
    let rowHeight: Double
    /// Pictures of the typed rows, only while the line folds or opens.
    var rows: [UIImage] = []
    var motion: FoldMotion

    init(name: String, rowHeight: Double, motion: FoldMotion) {
        (self.name, self.rowHeight, self.motion) = (name, rowHeight, motion)
    }
}

/// The typed rows slide up into the first one and blur away, and the name sharpens in their place.
struct FoldedLineView: View {
    let model: FoldedLineModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let motion = model.motion
        ZStack(alignment: .topLeading) {
            ForEach(Array(model.rows.enumerated()), id: \.offset) { row, image in
                let shown = motion.row(row)
                Image(uiImage: image)
                    .blur(radius: reduceMotion ? 0 : 4.5 * (1 - shown))
                    .opacity(FoldMotion.opacity(shown))
                    .offset(y: Double(row) * model.rowHeight * (reduceMotion ? 1 : shown))
            }
            Text(model.name)
                .font(.body)
                .lineLimit(1)
                .fixedSize()
                .blur(radius: reduceMotion ? 0 : 4.5 * (1 - motion.name))
                .opacity(FoldMotion.opacity(motion.name))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The text view already reads out what the user typed.
        .accessibilityHidden(true)
    }
}
