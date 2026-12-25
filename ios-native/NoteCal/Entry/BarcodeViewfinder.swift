import SwiftUI

/// Darkens the camera around a frame with a faint barcode to line up with. The scanner still reads codes outside it.
struct BarcodeViewfinder: View {
    private static let shape = RoundedRectangle(cornerRadius: 20)

    let isScanning: Bool

    var body: some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width * 0.86, 400), height = width * 0.5
            // Above the middle, so a result does not cover it.
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height * 0.38)
            Color.black.opacity(isScanning ? 0.5 : 0.25)
                .overlay { Self.shape.frame(width: width, height: height).position(center).blendMode(.destinationOut) }
                .compositingGroup()
            BarcodeSkeleton()
                .fill(.white.opacity(0.35))
                .padding(.horizontal, 36)
                .padding(.vertical, 32)
                .frame(width: width, height: height)
                .position(center)
                .opacity(isScanning ? 1 : 0)
            corners.frame(width: width, height: height).position(center)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var corners: some View {
        Self.shape.strokeBorder(.white, lineWidth: 3.5)
            .mask { HStack { Color.black.frame(width: 32); Spacer(); Color.black.frame(width: 32) } }
            .mask { VStack { Color.black.frame(height: 32); Spacer(); Color.black.frame(height: 32) } }
    }
}

/// The bars of an EAN-13 code. The guard bars at both ends and in the middle reach lower, as on a package.
private struct BarcodeSkeleton: Shape {
    private static let modules = "10100110010010011011110101000110110001010111101010100010010010001110100111001011001101101100101"
        .map { $0 == "1" }

    func path(in rect: CGRect) -> Path {
        let count = Self.modules.count, module = rect.width / Double(count)
        var path = Path(), index = 0
        while index < count {
            guard Self.modules[index] else { index += 1; continue }
            let end = Self.modules[index...].firstIndex(of: false) ?? count
            let isGuard = index < 3 || end > count - 3 || abs(index - count / 2) < 3
            path.addRect(CGRect(x: rect.minX + Double(index) * module, y: rect.minY, width: Double(end - index) * module,
                                height: rect.height * (isGuard ? 1 : 0.88)))
            index = end
        }
        return path
    }
}

#Preview { BarcodeViewfinder(isScanning: true).background(.gray) }
