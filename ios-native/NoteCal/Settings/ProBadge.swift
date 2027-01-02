import SwiftUI

struct ProBadge: View {
    static let gradient = Gradient(colors: [Color(hex: 0xA9B4FF), deep])
    private static let deep = Color(hex: 0x3558E0)

    @ScaledMetric private var height: Double

    init(height: Double = 25, relativeTo style: Font.TextStyle = .headline) {
        _height = ScaledMetric(wrappedValue: height, relativeTo: style)
    }

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 52, y: size.height / 26)
            let bite = Path(circles: [(42, 2.5, 5.5), (47.5, 8.5, 5.2), (50.3, 15.3, 4)])
            let pill = Path(roundedRect: CGRect(x: 1, y: 2, width: 48, height: 22), cornerRadius: 11).subtracting(bite)
            context.fill(pill, with: .linearGradient(
                Self.gradient, startPoint: CGPoint(x: 1, y: 2), endPoint: CGPoint(x: 49, y: 24)
            ))
            context.fill(Path(circles: [(47.4, 3.4, 1.3), (51, 7.6, 0.95)]), with: .color(Self.deep))
            context.draw(Text("Pro").font(.system(size: 13, weight: .bold)).foregroundStyle(.white), at: CGPoint(x: 21.5, y: 13))
        }
        .frame(width: height * 2, height: height)
        .accessibilityElement()
        .accessibilityLabel("Pro")
    }
}

private extension Path {
    init(circles: [(x: Double, y: Double, radius: Double)]) {
        self.init()
        for circle in circles {
            addEllipse(in: CGRect(x: circle.x, y: circle.y, width: 0, height: 0).insetBy(dx: -circle.radius, dy: -circle.radius))
        }
    }
}

#Preview {
    ProBadge().padding().background(.yellow)
}
