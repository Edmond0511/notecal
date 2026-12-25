import SwiftUI

/// What the number of a calculation page means.
struct SetupLoadingWords: View {
    let title: String
    let detail: String?

    @ScaledMetric(relativeTo: .title3) private var detailSize = 21

    var body: some View {
        VStack(spacing: 5) {
            Text(title).font(.largeTitle.bold()).tracking(-0.75)
            if let detail { Text(detail).font(.system(size: detailSize)).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .readableWidth()
    }
}
