import Foundation

/// Dots on springs that carry over from one shape to the next.
public struct DotSwarm: Sendable {
    public enum Kind: Sendable { case symbol, number, wave, sheet, globe, ring, scene, balls }

    public private(set) var positions: [SIMD3<Double>]
    /// Dot to index in the last target.
    public private(set) var targetIndex: [Int]
    public private(set) var isSettled = true

    private var velocities: [SIMD3<Double>]
    private var targets: [SIMD3<Double>]
    private var keys: [Int]?
    private var split: Int?
    private var kind: Kind
    private var delays: [Double]
    private var sinceDeparture = Double.infinity

    public init(points: [SIMD3<Double>], keys: [Int]? = nil, kind: Kind) {
        positions = points
        targets = points
        targetIndex = Array(points.indices)
        velocities = Array(repeating: .zero, count: points.count)
        delays = Array(repeating: 0, count: points.count)
        self.keys = keys
        self.kind = kind
    }

    public mutating func move(to points: [SIMD3<Double>], keys: [Int]? = nil, kind: Kind, staggered: Bool = false, split: Int? = nil) {
        let old = self.kind
        if kind != old || kind == .number || kind == .symbol || kind == .scene {
            targetIndex = match(points, keys: keys, kind: kind, split: split)
        }
        update(points: points)
        // A picture waits until the number above it and its words have changed.
        let wait = split != nil && self.split != nil ? 0.45 : 0
        self.keys = keys
        self.kind = kind
        self.split = split
        // Dragging a ruler changes the number many times a second, so those dots leave at once.
        if kind != old || kind == .symbol || kind == .scene || (kind == .number && staggered) { depart(pictureWait: wait) }
    }

    public mutating func update(points: [SIMD3<Double>]) {
        targets = points
        isSettled = false
    }

    /// Takes over a turn around y from `DotCamera.takeSpin`, with the same sense as its projection.
    public mutating func rotate(by angle: Double, speed: Double) {
        let c = cos(angle), s = sin(angle)
        for dot in positions.indices {
            let p = positions[dot], v = velocities[dot]
            positions[dot] = SIMD3(p.x * c + p.z * s, p.y, p.z * c - p.x * s)
            velocities[dot] = SIMD3(v.x * c + v.z * s + speed * positions[dot].z, v.y, v.z * c - v.x * s - speed * positions[dot].x)
        }
        isSettled = false
    }

    /// Keeps every dot of a flat `.scene` where it is on screen when the area around it changes.
    public mutating func reframe(scale: Double, down: Double) {
        for dot in positions.indices {
            let point = positions[dot]
            positions[dot] = SIMD3(point.x * scale, point.y * scale + down * (640 + point.z) / 640, point.z)
        }
    }

    public mutating func step(_ dt: Double) {
        guard !isSettled else { return }
        let dt = min(max(dt, 0), 0.034), half = dt / 2
        let stiffness: Double = kind == .wave || kind == .sheet || kind == .globe || kind == .scene ? 120 : 96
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

    public mutating func snap() {
        for dot in positions.indices {
            positions[dot] = targets[targetIndex[dot]]
            velocities[dot] = .zero
        }
        sinceDeparture = .infinity
        isSettled = true
    }

    /// Staggers the start and pushes each dot sideways, so paths curve.
    private mutating func depart(pictureWait: Double) {
        let isRing = kind == .ring, push = isRing ? 1.5 : 0.55
        var seed = 77
        for dot in positions.indices {
            seed = seed * 16807 % 2_147_483_647
            let jitter = Double(seed) / 2_147_483_647
            let target = targets[targetIndex[dot]], path = target - positions[dot]
            delays[dot] = isRing ? jitter * 0.16 : min(max((target.x + 181) / 362, 0), 1) * 0.2 + jitter * 0.05
            if let split, targetIndex[dot] >= split { delays[dot] += pictureWait }
            velocities[dot] += SIMD3(-path.y, path.x, 0) * push
        }
        sinceDeparture = 0
    }

    private func match(_ points: [SIMD3<Double>], keys newKeys: [Int]?, kind newKind: Kind, split newSplit: Int?) -> [Int] {
        var result = targetIndex
        var dots = Array(positions.indices), open = Array(points.indices)
        if let keys, let newKeys {
            var dotAt = targetIndex
            for dot in dots { dotAt[targetIndex[dot]] = dot }
            let places = Dictionary(grouping: keys.indices) { keys[$0] }
            var kept = Set<Int>(), taken = Set<Int>()
            for (key, newPlaces) in Dictionary(grouping: newKeys.indices, by: { newKeys[$0] }) {
                guard let oldPlaces = places[key] else { continue }
                // An equal digit can have a few more or fewer dots, so spread the difference along it.
                let shared = min(oldPlaces.count, newPlaces.count)
                for step in 0..<shared {
                    let dot = dotAt[oldPlaces[step * oldPlaces.count / shared]], index = newPlaces[step * newPlaces.count / shared]
                    result[dot] = index
                    kept.insert(dot)
                    taken.insert(index)
                }
            }
            open.removeAll(where: taken.contains)
            dots.removeAll(where: kept.contains)
        }
        let isRound = newKind == .ring || newKind == .globe || (newKind != .wave && newKind != .sheet && newKind != .scene && (kind == .ring || kind == .globe))
        // Number and picture keep their own dots. On the first page the highest dots go to the number.
        let spelled = split.map { old in dots.filter { targetIndex[$0] < old } }
            ?? Array(dots.sorted { positions[$0].y < positions[$1].y }.prefix(newSplit ?? 0))
        let isSpelled = Set(newSplit == nil ? [] : spelled)
        for number in [true, false] {
            let from = dots.filter { isSpelled.contains($0) == number }, to = open.filter { ($0 < newSplit ?? 0) == number }
            for (dot, index) in zip(Self.order(from, of: positions, isRound: isRound), Self.order(to, of: points, isRound: isRound)) {
                result[dot] = index
            }
        }
        return result
    }

    /// Neighbors in space end up neighbors in the list: columns from left to right, or wedges clockwise from the top.
    private static func order(_ indices: [Int], of points: [SIMD3<Double>], isRound: Bool) -> [Int] {
        let places = points.map { point in
            guard isRound else { return SIMD2(point.x, point.y) }
            let angle = atan2(point.y, point.x) + .pi / 2
            return SIMD2(angle < 0 ? angle + 2 * .pi : angle, hypot(point.x, point.y))
        }
        let strip = isRound ? 12 : max(4, Int(Double(indices.count).squareRoot().rounded()))
        let sorted = indices.sorted { places[$0].x < places[$1].x }
        return stride(from: 0, to: sorted.count, by: strip).flatMap { start in
            sorted[start..<min(start + strip, sorted.count)].sorted { places[$0].y < places[$1].y }
        }
    }
}
