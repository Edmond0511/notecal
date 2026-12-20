import SwiftUI

/// Darkens the camera around a frame to aim at. The scanner still reads codes outside it.
struct BarcodeViewfinder: View {
    private static let shape = RoundedRectangle(cornerRadius: 20)

    var body: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width * 0.78, 360)
            let height = width * 0.56
            Color.black.opacity(0.55)
                .overlay { Self.shape.frame(width: width, height: height).blendMode(.destinationOut) }
                .compositingGroup()
                .overlay {
                    corners.frame(width: width, height: height)
                        .overlay(alignment: .top) { hint.alignmentGuide(.top) { $0[.bottom] + 16 } }
                }
        }
        .allowsHitTesting(false)
    }

    private var corners: some View {
        Self.shape.strokeBorder(.white, lineWidth: 3.5)
            .mask { HStack { Color.black.frame(width: 32); Spacer(); Color.black.frame(width: 32) } }
            .mask { VStack { Color.black.frame(height: 32); Spacer(); Color.black.frame(height: 32) } }
    }

    private var hint: some View {
        Label("Point camera at a barcode", systemImage: "barcode")
            .font(.subheadline.weight(.medium))
            .fixedSize()
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.clear, in: .capsule)
            .environment(\.colorScheme, .dark)
    }
}

#Preview { BarcodeViewfinder().background(.gray) }
