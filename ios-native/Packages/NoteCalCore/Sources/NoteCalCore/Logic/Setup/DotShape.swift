import Foundation

public enum DotShape: Equatable, Sendable {
    case sea(DotSea.Look)
    case ring(protein: Double, fat: Double, carbs: Double)
    /// A ring in one color. When open, its last part is pale.
    case meter(parts: [Double], isOpen: Bool)
    /// A row of balls. A positive slope falls from left to right.
    case balls(count: Int, slope: Double)

    public static let count = 900

    public var kind: DotSwarm.Kind {
        switch self {
        case .sea: .sea
        case .ring, .meter: .ring
        case .balls: .balls
        }
    }

    /// The sea moves all the time, so `DotSea` places its dots.
    public func layout() -> DotLayout {
        switch self {
        case .sea: DotLayout(points: [], dotSize: 0)
        case .ring(let protein, let fat, let carbs): Self.torus([protein, fat, carbs])
        case .meter(let parts, let isOpen): Self.meter(parts, isOpen: isOpen)
        case .balls(let count, let slope): Self.balls(count, slope: slope)
        }
    }
}

public struct DotLayout: Equatable, Sendable {
    public var points: [SIMD3<Double>]
    public var segments: [Int]?
    public var isPale: [Bool]?
    /// Every dot has a place, but the airy ring only shows half of them.
    public var isHidden: [Bool]?
    public var dotSize: Double
}

private extension DotShape {
    static let goldenAngle = 2.39996

    static func torus(_ values: [Double]) -> DotLayout {
        let gap = 0.075
        let slices = 75
        let dotsPerSlice = count / slices
        let total = values.reduce(0, +)
        let shares = values.map { $0 / total }
        var points: [SIMD3<Double>] = []
        var segments: [Int] = []
        for dot in 0..<count {
            let progress = (Double(dot / dotsPerSlice) + (dot.isMultiple(of: 2) ? 0.25 : 0.75)) / Double(slices)
            var segment = 0, end = shares[0]
            while segment < shares.count - 1, progress >= end {
                segment += 1
                end += shares[segment]
            }
            // Shares fill the circle minus the gaps, so each segment only adds the gaps before it.
            let angle = -Double.pi / 2 + gap * (Double(segment) + 0.5) + progress * (2 * .pi - Double(shares.count) * gap)
            let around = Double(dot % dotsPerSlice) / Double(dotsPerSlice) * 2 * .pi
            let radius = ringRadius + cos(around) * tubeRadius
            points.append(SIMD3(cos(angle) * radius, sin(angle) * radius, sin(around) * tubeRadius))
            segments.append(segment)
        }
        return DotLayout(points: points, segments: segments, isHidden: points.indices.map { !$0.isMultiple(of: 2) }, dotSize: 5.4)
    }

    static func meter(_ parts: [Double], isOpen: Bool) -> DotLayout {
        var layout = torus(parts)
        layout.isPale = layout.segments!.map { isOpen && $0 == parts.count - 1 }
        layout.segments = nil
        return layout
    }

    static func balls(_ balls: Int, slope: Double) -> DotLayout {
        let radius = min(15, 190 / Double(balls))
        let points = (0..<count).map { dot in
            let ball = dot * balls / count, first = (ball * count + balls - 1) / balls, next = ((ball + 1) * count + balls - 1) / balls
            let up = 1 - 2 * (Double(dot - first) + 0.5) / Double(next - first), around = Double(dot - first) * goldenAngle
            let progress = balls == 1 ? 0.5 : Double(ball) / Double(balls - 1), out = (1 - up * up).squareRoot() * radius
            // From pale today to dark on the last day.
            let depth = 0.1 + progress * 0.6 - sin(around) * out / radius * 0.25
            return DotCamera.flat(x: (progress - 0.5) * 2 * DotShape.courseReach.x + cos(around) * out,
                                  y: (progress - 0.5) * 2 * DotShape.courseReach.y * slope + up * radius, depth: depth)
        }
        return DotLayout(points: points, dotSize: 4.4)
    }
}

extension DotShape {
    static let ringRadius = 150.0, tubeRadius = 15.0
    /// The width and height that every shape but the sea needs.
    public static let area = (width: 402.0, height: 340.0)
    /// From the middle to the first and last ball.
    public static let courseReach = (x: 186.0, y: 50.0)
}
