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
        "1": DotTubes(lines: [[SIMD2(0, 0.22), SIMD2(0.24, 0.03)], [SIMD2(0.27, -radius), SIMD2(0.27, 1 + radius)]], width: 0.27),
        "2": DotTubes(lines: [arc(0.29, 0.285, 0.28, 0.285, 195, 395) + [SIMD2(0.01, 1), SIMD2(0.58, 1)]], width: 0.58),
        "3": DotTubes(lines: [arc(0.28, 0.25, 0.26, 0.25, 205, 450) + arc(0.28, 0.75, 0.3, 0.25, 270, 515)], width: 0.58),
        "4": DotTubes(lines: [[SIMD2(0.66, 0.74), SIMD2(0, 0.74), SIMD2(0.44, 0)], [SIMD2(0.47, -radius), SIMD2(0.47, 1 + radius)]], width: 0.66),
        "5": DotTubes(lines: [[SIMD2(0.54, 0), SIMD2(0.1, 0), SIMD2(0.057, 0.466)] + arc(0.28, 0.68, 0.3, 0.32, 222, 510)], width: 0.58),
        "6": DotTubes(lines: [six], width: 0.6),
        "7": DotTubes(lines: [[SIMD2(0, 0), SIMD2(0.58, 0), SIMD2(0.18, 1 + radius)]], width: 0.58),
        "8": DotTubes(lines: [arc(0.3, 0.24, 0.25, 0.24, 90, 450) + arc(0.3, 0.74, 0.3, 0.26, -90, 270)], width: 0.6),
        "9": DotTubes(lines: [six.map { SIMD2(0.6 - $0.x, 1 - $0.y) }], width: 0.6),
        "'": DotTubes(lines: [[SIMD2(0, -radius), SIMD2(0, 0.2)]], width: 0),
        "\"": DotTubes(lines: [[SIMD2(0, -radius), SIMD2(0, 0.2)], [SIMD2(0.25, -radius), SIMD2(0.25, 0.2)]], width: 0.25),
    ]

    static func symbol(_ sex: Sex) -> DotTubes {
        switch sex {
        case .female: DotTubes(lines: [arc(0.33, 0.33, 0.33, 0.33, 90, 450), [SIMD2(0.33, 0.66), SIMD2(0.33, 1.2)], [SIMD2(0.1, 0.95), SIMD2(0.56, 0.95)]], width: 0.66)
        case .male: DotTubes(lines: [arc(0.33, 0.77, 0.33, 0.33, -45, 315), [SIMD2(0.563, 0.537), SIMD2(1, 0.1)], [SIMD2(0.66, 0.1), SIMD2(1, 0.1), SIMD2(1, 0.44)]], width: 1)
        case .other: DotTubes(lines: [arc(0.33, 0.33, 0.33, 0.33, 90, 450)], width: 0.66)
        }
    }

    private static let six = [SIMD2(0.5, 0.03), SIMD2(0.36, 0), SIMD2(0.22, 0.06), SIMD2(0.1, 0.2), SIMD2(0.03, 0.4)] + arc(0.3, 0.68, 0.3, 0.32, 180, 540)

    /// Degrees, clockwise from the right.
    static func arc(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ from: Double, _ to: Double) -> Line {
        (0...48).map { step in
            let angle = (from + (to - from) * Double(step) / 48) * .pi / 180
            return SIMD2(x + cos(angle) * width, y + sin(angle) * height)
        }
    }

    var length: Double { lines.reduce(0) { $0 + Self.length($1) } }

    /// `count` dots wound evenly around the lines, one turn every `pitch`, neighbors in the list next to each other on the tube.
    func dots(_ count: Int, pitch: Double, phase: Double) -> [SIMD3<Double>] {
        let spacing = length / Double(count)
        var line = 0, corner = 0, passed = 0.0
        return (0..<count).map { dot in
            let distance = (Double(dot) + 0.5) * spacing
            var step = lines[line][corner + 1] - lines[line][corner], size = hypot(step.x, step.y)
            while distance > passed + size, line < lines.count - 1 || corner < lines[line].count - 2 {
                passed += size
                corner += 1
                if corner == lines[line].count - 1 { (line, corner) = (line + 1, 0) }
                step = lines[line][corner + 1] - lines[line][corner]
                size = hypot(step.x, step.y)
            }
            let center = lines[line][corner] + step * ((distance - passed) / size)
            let angle = distance / pitch * 2 * .pi + phase, out = cos(angle) * Self.radius / size
            return SIMD3(center.x - step.y * out, center.y + step.x * out, sin(angle) * Self.radius)
        }
    }

    private static func length(_ line: Line) -> Double {
        zip(line, line.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }
}
