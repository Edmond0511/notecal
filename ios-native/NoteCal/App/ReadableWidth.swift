import SwiftUI

extension View {
    /// Keeps full-screen content at phone width on iPad, centered.
    func readableWidth() -> some View {
        frame(maxWidth: 560).frame(maxWidth: .infinity)
    }
}
