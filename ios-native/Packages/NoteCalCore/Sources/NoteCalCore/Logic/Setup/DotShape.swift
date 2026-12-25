import Foundation

public enum DotShape: Equatable, Sendable {
    case sex(Sex)
    case number(String)
    case wave(amplitude: Double)
    /// A positive slope falls from left to right.
    case tube(slope: Double)
    case globe
    case ring(protein: Double, fat: Double, carbs: Double)

    public static let count = 900

    public func layout(phase: Double = 0) -> DotLayout {
        switch self {
        case .sex(let sex): Self.symbol(sex)
        case .number(let text): text.isEmpty ? Self.sphere : Self.number(text)
        case .wave(let amplitude): Self.wave(amplitude: amplitude, phase: phase)
        case .tube(let slope): Self.tube(slope: slope, phase: phase)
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

    static func symbol(_ sex: Sex) -> DotLayout {
        let tubes = DotTubes.symbol(sex), scale = 178.0
        let middle = sex == .other ? 0.33 : 0.6
        let dots = tubes.dots(around: 12, spacing: tubes.length * 12 / Double(count))
        return DotLayout(points: filled(dots, count: count).map { deep($0 - SIMD3(tubes.width / 2, middle, 0), scale: scale) }, dotSize: 5)
    }

    static func number(_ text: String) -> DotLayout {
        // Digits share one width and one number of dots, so the others stay put when one changes.
        let glyphs = text.map { character in
            let tubes = DotTubes.digits[character]!
            return (code: Int(character.unicodeScalars.first!.value), isDigit: character.isNumber, tubes: tubes, width: character.isNumber ? 0.6 : tubes.width)
        }
        let border = 2 * DotTubes.radius, gap = 0.12
        let width = glyphs.reduce(-gap) { $0 + $1.width + border + gap }
        let scale = min(338 / width, 168 / (1 + border))
        let longest = DotTubes.digits["8"]!.length * 0.94
        // Marks are so short that they need closer rings to read as strokes.
        let markSpacing = 0.65
        let length = glyphs.reduce(0) { $0 + ($1.isDigit ? longest : $1.tubes.length / markSpacing) }
        let around = max(6, Int((2 * .pi * DotTubes.radius * Double(count) / length).squareRoot().rounded()))
        let spacing = length * Double(around) / Double(count)
        let dots = glyphs.map { $0.tubes.dots(around: around, spacing: $0.isDigit ? spacing : spacing * markSpacing) }
        let marks = zip(glyphs, dots).reduce(0) { $0 + ($1.0.isDigit ? 0 : $1.1.count) }
        let share = (count - marks) / max(glyphs.count(where: \.isDigit), 1)
        var points: [SIMD3<Double>] = [], keys: [Int] = []
        var left = -width / 2 + DotTubes.radius
        for (place, glyph) in glyphs.enumerated() {
            let total = place == glyphs.count - 1 ? count - points.count : glyph.isDigit ? share : dots[place].count
            let offset = SIMD3(left + (glyph.width - glyph.tubes.width) / 2, -0.5, 0)
            points += filled(dots[place], count: total).map { deep($0 + offset, scale: scale) }
            keys += Array(repeating: place * 128 + glyph.code, count: total)
            left += glyph.width + border + gap
        }
        return DotLayout(points: points, keys: keys, dotSize: min(max(spacing * 0.6 * scale, 3), 6), digitHeight: (1 + border) * scale)
    }

    /// Dots a shape has no room for hide behind its others.
    static func filled(_ dots: [SIMD3<Double>], count: Int) -> [SIMD3<Double>] {
        (0..<count).map { dots[$0 < dots.count ? $0 : $0 * 7 % dots.count] }
    }

    /// Tubes are deeper than wide, up to the depth of the results ring, but small digits would smear when they turn.
    static func deep(_ point: SIMD3<Double>, scale: Double) -> SIMD3<Double> {
        SIMD3(point.x * scale, point.y * scale, point.z * min(scale * 1.8, 23 / DotTubes.radius))
    }

    static func wave(amplitude: Double, phase: Double) -> DotLayout {
        let points = (0..<count).map { dot in
            let x = -190 + Double(dot % 30) * 13.1
            let z = -170 + Double(dot / 30) * 11.7
            let ripple = sin(x * 0.026 + z * 0.013 - phase) * amplitude
            let swell = cos(z * 0.03 + phase * 0.6) * amplitude * 0.5
            return SIMD3(x, -34 + ripple + swell, z)
        }
        return DotLayout(points: points, dotSize: 4.7)
    }

    static func tube(slope: Double, phase: Double) -> DotLayout {
        let around = 12, rings = count / around
        let points = (0..<count).map { dot in
            let ring = dot / around
            let progress = Double(ring) / Double(rings - 1)
            let x = -168 + progress * 336
            let ease = min(max((progress - 0.06) / 0.88, 0), 1), rise = ease * ease * (3 - 2 * ease)
            let ripple = sin(x * 0.03 - phase * 2) * 7
            // The camera looks from the side and above, which would tilt a level tube.
            let leveling = x * -0.052
            let angle = (Double(dot % around) + (ring.isMultiple(of: 2) ? 0 : 0.5)) / Double(around) * 2 * .pi
            return SIMD3(
                x,
                -10 + (rise * 2 - 1) * 96 * slope + ripple + leveling + cos(angle) * 24,
                cos(x * 0.018 + phase * 1.2) * 8 + sin(angle) * 24
            )
        }
        return DotLayout(points: points, dotSize: 4.6)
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
