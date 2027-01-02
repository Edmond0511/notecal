import SwiftUI

extension View {
    /// The glass bubble of a tip, with its tail on `edge`.
    func tipBubble(tail edge: VerticalEdge) -> some View {
        font(.callout.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .padding(edge == .bottom ? .bottom : .top, BubbleShape.tail.height)
            .contentShape(.rect)
            .glassEffect(.home, in: BubbleShape(edge: edge))
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }
}

/// Rounded, with a small tail on one edge, near its leading end.
private struct BubbleShape: Shape {
    let edge: VerticalEdge

    static let tail = CGSize(width: 16, height: 8)
    private static let tailCenter = 26.0
    /// Ends where the tail starts. A rounder corner leaves a nick between them.
    private static let cornerRadius = 18.0

    func path(in rect: CGRect) -> Path {
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - Self.tail.height)
        let (middle, half) = (rect.minX + Self.tailCenter, Self.tail.width / 2)
        var tail = Path()
        tail.move(to: CGPoint(x: middle - half, y: body.maxY - 1))
        tail.addLine(to: CGPoint(x: middle - half, y: body.maxY))
        tail.addCurve(to: CGPoint(x: middle, y: rect.maxY), control1: CGPoint(x: middle - half / 2, y: body.maxY), control2: CGPoint(x: middle - half / 3, y: rect.maxY))
        tail.addCurve(to: CGPoint(x: middle + half, y: body.maxY), control1: CGPoint(x: middle + half / 3, y: rect.maxY), control2: CGPoint(x: middle + half / 2, y: body.maxY))
        tail.addLine(to: CGPoint(x: middle + half, y: body.maxY - 1))
        let path = Path(roundedRect: body, cornerRadius: Self.cornerRadius, style: .circular).union(tail)
        return edge == .bottom ? path : path.applying(CGAffineTransform(translationX: 0, y: rect.minY + rect.maxY).scaledBy(x: 1, y: -1))
    }
}
