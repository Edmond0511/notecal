import Foundation

public enum DotShape: Equatable, Sendable {
    case sex(Sex)
    case number(String)
    case wave(amplitude: Double, slope: Double)
    case globe
    case ring(protein: Double, fat: Double, carbs: Double)

    public static let count = 900

    public func layout(phase: Double = 0) -> DotLayout {
        switch self {
        case .sex(let sex): Self.symbol(sex)
        case .number(let text): text.isEmpty ? Self.sphere : Self.number(text)
        case .wave(let amplitude, let slope): Self.wave(amplitude: amplitude, slope: slope, phase: phase)
        case .globe: Self.sphere
        case .ring(let protein, let fat, let carbs): Self.torus([protein, fat, carbs])
        }
    }
}

public struct DotLayout: Equatable, Sendable {
    public var points: [SIMD3<Double>]
    public var keys: [Int]?
    public var segments: [Int]?
    public var dotSize: Double
    public var digitHeight: Double?
}

private extension DotShape {
    static let goldenAngle = 2.39996

    /// The same scatter on every launch, 0...1.
    static let scatter: [Double] = {
        var seed = 77
        return (0..<count).map { _ in
            seed = seed * 16807 % 2_147_483_647
            return Double(seed) / 2_147_483_647
        }
    }()

    static func dotSize(area: Double, scale: Double) -> Double {
        min(max((area * scale * scale / Double(count)).squareRoot() * 0.8, 2.5), 6)
    }

    static func symbol(_ sex: Sex) -> DotLayout {
        let index = switch sex {
        case .female: 0
        case .male: 1
        case .other: 2
        }
        let glyph = SetupGlyphs.shared.symbols[index]
        let scale = 0.8
        let points = zip(glyph.points, scatter).map { point, random in
            SIMD3((point.x - 200) * scale, (point.y - 200) * scale, (random - 0.5) * 30)
        }
        return DotLayout(points: points, dotSize: dotSize(area: glyph.area, scale: scale))
    }

    static func number(_ text: String) -> DotLayout {
        let glyphs = SetupGlyphs.shared
        let characters = text.map { (code: Int($0.unicodeScalars.first!.value), glyph: glyphs.digits[String($0)]!) }
        let width = characters.reduce(0) { $0 + $1.glyph.advance }
        let area = characters.reduce(0) { $0 + $1.glyph.area }
        let scale = min(338 / width, 168 / glyphs.capHeight)
        var points: [SIMD3<Double>] = []
        var keys: [Int] = []
        var left = -width * scale / 2
        for (place, character) in characters.enumerated() {
            let glyph = character.glyph
            let share = Int((Double(count) * glyph.area / area).rounded())
            let dots = place == characters.count - 1 ? count - points.count : min(glyph.points.count, share)
            for dot in 0..<dots {
                let point = glyph.points[dot % glyph.points.count]
                points.append(SIMD3(
                    left + (point.x - 30) * scale,
                    (point.y - 40 - glyphs.capHeight / 2) * scale,
                    (scatter[(dot * 3 + place * 200) % count] - 0.5) * 26
                ))
                keys.append((place * 128 + character.code) * 1024 + dot)
            }
            left += glyph.advance * scale
        }
        return DotLayout(points: points, keys: keys, dotSize: dotSize(area: area, scale: scale), digitHeight: glyphs.capHeight * scale)
    }

    static func wave(amplitude: Double, slope: Double, phase: Double) -> DotLayout {
        let points = (0..<count).map { dot in
            let x = -190 + Double(dot % 30) * 13.1
            let z = -170 + Double(dot / 30) * 11.7
            let ripple = sin(x * 0.026 + z * 0.013 - phase) * amplitude
            let swell = cos(z * 0.03 + phase * 0.6) * amplitude * 0.5
            return SIMD3(x, -34 + x * 0.36 * slope + ripple + swell, z)
        }
        return DotLayout(points: points, dotSize: 4.7)
    }

    static let sphere: DotLayout = {
        let radius = 142.0
        let points = (0..<count).map { dot in
            let y = 1 - 2 * (Double(dot) + 0.5) / Double(count)
            let ringRadius = (1 - y * y).squareRoot() * radius
            let angle = Double(dot) * goldenAngle
            return SIMD3(cos(angle) * ringRadius, y * radius, sin(angle) * ringRadius)
        }
        return DotLayout(points: points, dotSize: 4.6)
    }()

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
            let segment = progress < shares[0] ? 0 : progress < shares[0] + shares[1] ? 1 : 2
            // Shares fill the circle minus three gaps, so each segment only adds the gaps before it.
            let angle = -Double.pi / 2 + gap * (Double(segment) + 0.5) + progress * (2 * .pi - 3 * gap)
            let around = Double(dot % dotsPerSlice) / Double(dotsPerSlice) * 2 * .pi
            let radius = 142 + cos(around) * 23
            points.append(SIMD3(cos(angle) * radius, sin(angle) * radius, sin(around) * 23))
            segments.append(segment)
        }
        return DotLayout(points: points, segments: segments, dotSize: 5)
    }
}
