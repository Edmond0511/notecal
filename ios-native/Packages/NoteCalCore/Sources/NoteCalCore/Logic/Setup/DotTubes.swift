import Foundation

/// Digits and symbols as center lines, which `DotShape` wraps in dots like the tube of the results ring.
/// Units: 1 is the height of a digit's center line, y points down.
struct DotTubes {
    typealias Line = [SIMD2<Double>]

    var lines: [Line]
    var width: Double

    static let radius = 0.092

    static let digits: [Character: DotTubes] = [
        "0": DotTubes(lines: [arc(0.3, 0.5, 0.3, 0.5, -90, 270)], width: 0.6),
        "1": DotTubes(lines: [[SIMD2(0.27, -radius), SIMD2(0.27, 1 + radius)], [SIMD2(0.27, 0.01), SIMD2(0, 0.22)]], width: 0.27),
        "2": DotTubes(lines: [arc(0.29, 0.285, 0.28, 0.285, 195, 395) + bend(SIMD2(0.52, 0.45), SIMD2(-0.05, 1), SIMD2(0.58, 1)) + [SIMD2(0.58, 1)]], width: 0.58),
        "3": DotTubes(lines: [arc(0.28, 0.25, 0.26, 0.25, 205, 450), arc(0.28, 0.75, 0.3, 0.25, 278, 515)], width: 0.58),
        "4": DotTubes(lines: [[SIMD2(0.47, -radius), SIMD2(0.47, 1 + radius)], [SIMD2(0.45, 0)] + bend(SIMD2(0.45, 0), SIMD2(-0.04, 0.74), SIMD2(0.7, 0.74)) + [SIMD2(0.7, 0.74)]], width: 0.68),
        "5": DotTubes(lines: [[SIMD2(0.54, 0)] + bend(SIMD2(0.54, 0), SIMD2(0.07, 0), SIMD2(0.04, 0.53)) + [SIMD2(0.04, 0.53)], arc(0.28, 0.68, 0.3, 0.32, 225, 510)], width: 0.58),
        "6": DotTubes(lines: six, width: 0.6),
        "7": DotTubes(lines: [[SIMD2(0, 0)] + bend(SIMD2(0, 0), SIMD2(0.6, 0), SIMD2(0.18, 1 + radius)) + [SIMD2(0.18, 1 + radius)]], width: 0.58),
        "8": DotTubes(lines: [arc(0.3, 0.74, 0.3, 0.26, 0, 360), arc(0.3, 0.24, 0.25, 0.24, 0, 360)], width: 0.6),
        "9": DotTubes(lines: six.map { $0.map { SIMD2(0.6 - $0.x, 1 - $0.y) } }, width: 0.6),
        "'": DotTubes(lines: [[SIMD2(0, -radius), SIMD2(0, 0.22)]], width: 0),
        "\"": DotTubes(lines: [[SIMD2(0, -radius), SIMD2(0, 0.22)], [SIMD2(0.32, -radius), SIMD2(0.32, 0.22)]], width: 0.32),
    ]

    static func symbol(_ sex: Sex) -> DotTubes {
        switch sex {
        case .female: DotTubes(lines: [arc(0.33, 0.33, 0.33, 0.33, 90, 450), [SIMD2(0.33, 0.66), SIMD2(0.33, 1.2)], [SIMD2(0.1, 0.95), SIMD2(0.56, 0.95)]], width: 0.66)
        case .male: DotTubes(lines: [arc(0.33, 0.77, 0.33, 0.33, -45, 315), [SIMD2(0.62, 0.1)] + bend(SIMD2(0.62, 0.1), SIMD2(1, 0.1), SIMD2(1, 0.48)) + [SIMD2(1, 0.48)], [SIMD2(0.563, 0.537), SIMD2(0.95, 0.15)]], width: 1)
        case .other: DotTubes(lines: [arc(0.33, 0.33, 0.33, 0.33, 90, 450)], width: 0.66)
        }
    }

    private static let six = [arc(0.3, 0.7, 0.3, 0.3, 180, 540), arc(0.54, 0.7, 0.54, 0.7, 270, 180)]

    /// Degrees, clockwise from the right.
    static func arc(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ from: Double, _ to: Double) -> Line {
        (0...48).map { step in
            let angle = (from + (to - from) * Double(step) / 48) * .pi / 180
            return SIMD2(x + cos(angle) * width, y + sin(angle) * height)
        }
    }

    /// The rounded corner at `b` on the way from `a` to `c`.
    static func bend(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>) -> Line {
        let radius = 0.13
        let u = (a - b) / hypot(a.x - b.x, a.y - b.y), v = (c - b) / hypot(c.x - b.x, c.y - b.y)
        let half = acos((u * v).sum()) / 2, middle = u + v
        let center = b + middle / hypot(middle.x, middle.y) * radius / sin(half)
        let start = b + u * radius / tan(half) - center, sweep = .pi - 2 * half
        let direction = u.x * v.y - u.y * v.x > 0 ? -1.0 : 1
        return (0...12).map { step in
            let angle = direction * sweep * Double(step) / 12, c = cos(angle), s = sin(angle)
            return center + SIMD2(start.x * c - start.y * s, start.x * s + start.y * c)
        }
    }

    var length: Double { lines.reduce(0) { $0 + Self.length($1) } }

    /// Rings of dots along the lines, every other one turned by half a dot. Where tubes meet, only their shared outside gets dots. A front has dots only on the side that faces you.
    func dots(around: Int, spacing: Double, isFront: Bool = false) -> [SIMD3<Double>] {
        var dots: [SIMD3<Double>] = []
        for line in lines {
            let isClosed = hypot(line[0].x - line.last!.x, line[0].y - line.last!.y) < 1e-6
            let rings = isClosed ? Int(Self.length(line) / spacing / 2) * 2 : max(Int(Self.length(line) / spacing), 2)
            let step = Self.length(line) / Double(isClosed ? rings : rings - 1)
            var corner = 0, passed = 0.0
            for ring in 0..<rings {
                let distance = Double(ring) * step
                var way = line[corner + 1] - line[corner], size = hypot(way.x, way.y)
                while distance > passed + size, corner < line.count - 2 {
                    passed += size
                    corner += 1
                    way = line[corner + 1] - line[corner]
                    size = hypot(way.x, way.y)
                }
                let center = line[corner] + way * ((distance - passed) / size)
                for dot in 0..<around {
                    let angle = isFront ? (1 + (Double(dot) + 0.5) / Double(around)) * .pi : (Double(dot) + (ring.isMultiple(of: 2) ? 0 : 0.5)) / Double(around) * 2 * .pi
                    let out = cos(angle) * Self.radius / size
                    let point = SIMD3(center.x - way.y * out, center.y + way.x * out, sin(angle) * Self.radius)
                    if isOutside(point), !dots.contains(where: { abs($0.x - point.x) < spacing && (($0 - point) * ($0 - point)).sum() < spacing * spacing * 0.5 }) {
                        dots.append(point)
                    }
                }
            }
        }
        return dots
    }

    private func isOutside(_ point: SIMD3<Double>) -> Bool {
        let reach = Self.radius * 0.95
        for line in lines {
            var start = line[0]
            for end in line.dropFirst() {
                defer { start = end }
                guard min(start.x, end.x) - reach < point.x, max(start.x, end.x) + reach > point.x,
                      min(start.y, end.y) - reach < point.y, max(start.y, end.y) + reach > point.y else { continue }
                let x = end.x - start.x, y = end.y - start.y, size = x * x + y * y
                let along = size > 0 ? min(max(((point.x - start.x) * x + (point.y - start.y) * y) / size, 0), 1) : 0
                let gapX = point.x - start.x - x * along, gapY = point.y - start.y - y * along
                if gapX * gapX + gapY * gapY + point.z * point.z < reach * reach { return false }
            }
        }
        return true
    }

    private static func length(_ line: Line) -> Double {
        zip(line, line.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }
}
