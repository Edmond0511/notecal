import SwiftUI

/// One page of the calculation: a number and what it means, or the answers being read.
struct SetupLoadingWords: View {
    let number: String?
    let title: String
    let detail: String?

    var body: some View {
        VStack(spacing: 0) {
            if let number { SetupNumber(text: number, size: 104) }
            VStack(spacing: 2) {
                Text(title).font(.title.bold())
                if let detail {
                    Text(detail)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .id(detail)
                        .transition(.blurReplace)
                }
            }
            .dotRoom("words", dim: 0.03)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .readableWidth()
    }
}
