import Foundation

/// Dots on springs that carry over from one shape to the next.
public struct DotSwarm: Sendable {
    public enum Kind: Sendable { case sea, ring, balls }

    public private(set) var positions: [SIMD3<Double>]
    /// Dot to index in the last target.
    public private(set) var targetIndex: [Int]
    public private(set) var isSettled = true

    private var velocities: [SIMD3<Double>]
    private var targets: [SIMD3<Double>]
    public private(set) var kind: Kind
    private var delays: [Double]
    private var sinceDeparture = Double.infinity

    public init(points: [SIMD3<Double>], kind: Kind) {
        positions = points
        targets = points
        targetIndex = Array(points.indices)
        velocities = Array(repeating: .zero, count: points.count)
        delays = Array(repeating: 0, count: points.count)
        self.kind = kind
    }

    public mutating func move(to points: [SIMD3<Double>], kind: Kind) {
        let old = self.kind
        if kind != old { targetIndex = match(points, kind: kind) }
        update(points: points)
        self.kind = kind
        if kind != old { depart() }
    }

    public mutating func update(points: [SIMD3<Double>]) {
        targets = points
        isSettled = false
    }

    public mutating func step(_ dt: Double) {
        guard !isSettled else { return }
        let dt = min(max(dt, 0), 0.034), half = dt / 2
        let stiffness: Double = kind == .sea ? 120 : 96
        var moving = false
        for dot in positions.indices {
            let target = targets[targetIndex[dot]]
            let start = min(max((sinceDeparture - delays[dot]) / 0.28, 0), 1), pull = start * start * (3 - 2 * start)
            let k = stiffness * pull + 3 * (1 - pull)
            let damping = 2 * k.squareRoot() * (1 - pull * 0.02) + (1 - pull) * 2
            var position = positions[dot], velocity = velocities[dot]
            for _ in 0..<2 {
                velocity += ((target - position) * k - velocity * damping) * half
                position += velocity * half
            }
            positions[dot] = position
            velocities[dot] = velocity
            let gap = target - position
            moving = moving || (velocity * velocity).sum() > 0.25 || (gap * gap).sum() > 0.025
        }
        sinceDeparture += dt
        isSettled = !moving
    }

    /// Staggers the start and pushes each dot sideways, so paths curve.
    private mutating func depart() {
        let isRing = kind == .ring, push = isRing ? 1.5 : 0.55
        var seed = 77
        for dot in positions.indices {
            seed = seed * 16807 % 2_147_483_647
            let jitter = Double(seed) / 2_147_483_647
            let target = targets[targetIndex[dot]], path = target - positions[dot]
            delays[dot] = isRing ? jitter * 0.16 : min(max((target.x + 181) / 362, 0), 1) * 0.2 + jitter * 0.05
            velocities[dot] += SIMD3(-path.y, path.x, 0) * push
        }
        sinceDeparture = 0
    }

    private func match(_ points: [SIMD3<Double>], kind newKind: Kind) -> [Int] {
        let isRound = newKind == .ring || kind == .ring
        var result = targetIndex
        for (dot, index) in zip(Self.order(positions, isRound: isRound), Self.order(points, isRound: isRound)) { result[dot] = index }
        return result
    }

    /// Neighbors in space end up neighbors in the list: columns from left to right, or wedges clockwise from the top.
    private static func order(_ points: [SIMD3<Double>], isRound: Bool) -> [Int] {
        let places = points.map { point in
            guard isRound else { return SIMD2(point.x, point.y) }
            let angle = atan2(point.y, point.x) + .pi / 2
            return SIMD2(angle < 0 ? angle + 2 * .pi : angle, hypot(point.x, point.y))
        }
        let strip = isRound ? 12 : max(4, Int(Double(points.count).squareRoot().rounded()))
        let sorted = points.indices.sorted { places[$0].x < places[$1].x }
        return stride(from: 0, to: sorted.count, by: strip).flatMap { start in
            sorted[start..<min(start + strip, sorted.count)].sorted { places[$0].y < places[$1].y }
        }
    }
}
