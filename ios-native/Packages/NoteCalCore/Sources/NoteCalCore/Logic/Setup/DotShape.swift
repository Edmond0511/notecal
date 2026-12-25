import Foundation

public indirect enum DotShape: Equatable, Sendable {
    case sex(Sex)
    case number(String)
    case wave(amplitude: Double)
    /// A positive slope falls from left to right.
    case sheet(slope: Double)
    case globe
    case moon
    /// The water behind "Reading your answers".
    case reading
    /// A calculation page: a number with a picture below it.
    case page(number: String, picture: DotShape)
    case ring(protein: Double, fat: Double, carbs: Double)
    /// A ring in one color. When open, its last part is pale.
    case meter(parts: [Double], isOpen: Bool)
    /// A row of balls. A positive slope falls from left to right.
    case balls(count: Int, slope: Double)

    public static let count = 900

    public func layout(phase: Double = 0, count: Int = count) -> DotLayout {
        switch self {
        case .sex(let sex): Self.symbol(sex)
        case .number(let text): text.isEmpty ? Self.sphere : Self.number(text, count: count)
        case .wave(let amplitude): Self.wave(amplitude: amplitude, phase: phase, count: count)
        case .sheet(let slope): Self.sheet(slope: slope, phase: phase, count: count)
        case .globe: Self.sphere
        case .moon: Self.moon(phase: phase, count: count)
        case .reading, .page: DotScene(self, stage: DotStage(isReading: self == .reading)).layout
        case .ring(let protein, let fat, let carbs): Self.torus([protein, fat, carbs])
        case .meter(let parts, let isOpen): Self.meter(parts, isOpen: isOpen)
        case .balls(let count, let slope): Self.balls(count, slope: slope)
        }
    }
}

public struct DotLayout: Equatable, Sendable {
    public var points: [SIMD3<Double>]
    /// The digit each dot belongs to, the same for equal digits in the same place.
    public var keys: [Int]?
    public var segments: [Int]?
    public var isPale: [Bool]?
    /// How large each dot is next to `dotSize`.
    public var sizes: [Double]?
    /// Dots before this index spell a number, the others draw a picture.
    public var split: Int?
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

    static func number(_ text: String, count: Int) -> DotLayout {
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
        // Too few dots to go all the way around would not read as digits.
        let isFront = count < Self.count, arc = isFront ? Double.pi : 2 * .pi
        let around = max(isFront ? 3 : 6, Int((arc * DotTubes.radius * Double(count) / length).squareRoot().rounded()))
        let spacing = length * Double(around) / Double(count)
        let dots = glyphs.map { $0.tubes.dots(around: around, spacing: $0.isDigit ? spacing : spacing * markSpacing, isFront: isFront) }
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

    static func wave(amplitude: Double, phase: Double, count: Int) -> DotLayout {
        let points = (0..<count).map { dot in
            let x = -190 + Double(dot % 30) * 13.1
            let z = -170 + Double(dot / 30) * (count == Self.count ? 11.7 : 351 / Double(count / 30))
            let ripple = sin(x * 0.026 + z * 0.013 - phase) * amplitude
            let swell = cos(z * 0.03 + phase * 0.6) * amplitude * 0.5
            return SIMD3(x, -34 + ripple + swell, z)
        }
        return DotLayout(points: points, dotSize: 4.7)
    }

    static func sheet(slope: Double, phase: Double, count: Int) -> DotLayout {
        let rows = min(25, count / 30), columns = count / rows
        let points = (0..<count).map { dot in
            // The camera turns with the slope, so the high side needs more sheet to run off the screen.
            let x = -333 + Double(dot % columns) / Double(columns - 1) * 666 - 67 * slope
            let z = -180 + Double(dot / columns) / Double(rows - 1) * 360
            let ease = min(max((x / 250 + 0.85) / 1.7, 0), 1), fall = ease * ease * (3 - 2 * ease)
            let ripple = sin(x * 0.026 + z * 0.013 - phase * 2) * 8 + cos(z * 0.03 + phase * 1.2) * 4
            return SIMD3(x, -62 + (fall * 2 - 1) * 114 * slope + ripple, z)
        }
        return DotLayout(points: points, dotSize: 6.6)
    }

    /// A lit crescent on a pale disc, which breathes a little.
    static func moon(phase: Double, count: Int) -> DotLayout {
        let radius = 146 + sin(phase) * 2.2
        let points = (0..<count).map { dot in
            let out = ((Double(dot) + 0.5) / Double(count)).squareRoot(), angle = Double(dot) * goldenAngle
            let x = cos(angle) * out, y = sin(angle) * out
            // The shadow is a second disc, moved up and to the right.
            let light = min(max((hypot(x - 0.42 * cos(0.42), y + 0.42 * sin(0.42)) - 0.81) / 0.15, 0), 1)
            return DotCamera.flat(x: x * radius, y: y * radius, depth: light * light * (3 - 2 * light))
        }
        return DotLayout(points: points, dotSize: 8.2)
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
            var segment = 0, end = shares[0]
            while segment < shares.count - 1, progress >= end {
                segment += 1
                end += shares[segment]
            }
            // Shares fill the circle minus the gaps, so each segment only adds the gaps before it.
            let angle = -Double.pi / 2 + gap * (Double(segment) + 0.5) + progress * (2 * .pi - Double(shares.count) * gap)
            let around = Double(dot % dotsPerSlice) / Double(dotsPerSlice) * 2 * .pi
            let radius = 142 + cos(around) * 23
            points.append(SIMD3(cos(angle) * radius, sin(angle) * radius, sin(around) * 23))
            segments.append(segment)
        }
        return DotLayout(points: points, segments: segments, dotSize: 5)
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
    /// From the middle to the first and last ball.
    public static let courseReach = (x: 186.0, y: 50.0)
}
