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
        case .sex(let sex): Self.symbol(sex, phase: phase)
        case .number(let text): text.isEmpty ? Self.sphere : Self.number(text, phase: phase)
        case .wave(let amplitude, let slope): Self.wave(amplitude: amplitude, slope: slope, phase: phase)
        case .globe: Self.sphere
        case .ring(let protein, let fat, let carbs): Self.torus([protein, fat, carbs])
        }
    }
}

public struct DotLayout: Equatable, Sendable {
    public var points: [SIMD3<Double>]
    /// The digit each dot belongs to, the same for equal digits in the same place.
    public var keys: [Int]?
    public var segments: [Int]?
    public var dotSize: Double
    public var digitHeight: Double?
}

private extension DotShape {
    static let goldenAngle = 2.39996

    static func symbol(_ sex: Sex, phase: Double) -> DotLayout {
        let tubes = DotTubes.symbol(sex), scale = 178.0
        let middle = sex == .other ? 0.33 : 0.6
        let points = tubes.dots(count, pitch: tubes.length / 72, phase: phase * 0.5).map {
            rippled(($0 - SIMD3(tubes.width / 2, middle, 0)) * scale, phase: phase)
        }
        return DotLayout(points: points, dotSize: 5)
    }

    static func number(_ text: String, phase: Double) -> DotLayout {
        // Digits share one width, so the others stay put when one changes.
        let glyphs = text.map { character in
            let tubes = DotTubes.digits[character]!
            return (code: Int(character.unicodeScalars.first!.value), tubes: tubes, width: character.isNumber ? 0.6 : tubes.width)
        }
        let border = 2 * DotTubes.radius, gap = 0.12
        let width = glyphs.reduce(-gap) { $0 + $1.width + border + gap }
        let length = glyphs.reduce(0) { $0 + $1.tubes.length }
        let scale = min(338 / width, 168 / (1 + border))
        let pitch = glyphs.count < 3 ? 0.056 : glyphs.count == 3 ? 0.066 : 0.085
        var points: [SIMD3<Double>] = [], keys: [Int] = []
        var left = -width / 2 + DotTubes.radius
        for (place, glyph) in glyphs.enumerated() {
            let share = Int((Double(count) * glyph.tubes.length / length).rounded())
            let dots = place == glyphs.count - 1 ? count - points.count : share
            points += glyph.tubes.dots(dots, pitch: pitch, phase: phase * 0.5).map {
                rippled(($0 + SIMD3(left + (glyph.width - glyph.tubes.width) / 2, -0.5, 0)) * scale, phase: phase)
            }
            keys += Array(repeating: place * 128 + glyph.code, count: dots)
            left += glyph.width + border + gap
        }
        let spacing = (length * 2 * .pi * DotTubes.radius / Double(count)).squareRoot() * scale
        return DotLayout(points: points, keys: keys, dotSize: min(max(spacing * 0.6, 3), 5.5), digitHeight: (1 + border) * scale)
    }

    /// The wave of the activity step, running through the depth of a shape.
    static func rippled(_ point: SIMD3<Double>, phase: Double) -> SIMD3<Double> {
        let ripple = sin(point.x * 0.022 + point.y * 0.012 - phase)
        return SIMD3(point.x, point.y + ripple * 2, point.z + ripple * 18)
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
