import Foundation

/// The moving dots of the calculation pages. Number and picture keep their own cameras, and their dots end up in one flat space, so they can trade places.
public struct DotScene: Sendable {
    public static let numberCount = 420

    private var shape: DotShape
    private var stage: DotStage
    private var clock: Double
    private var number = DotLayout(points: [], dotSize: 0)
    private var water: [SIMD2<Double>] = []
    private var numberCamera = DotCamera(), pictureCamera = DotCamera()
    private var pictureMiddle = 0.0, pictureHeight = 1.0

    public init(_ shape: DotShape, stage: DotStage, clock: Double = 0) {
        (self.shape, self.stage, self.clock) = (shape, stage, clock)
        numberCamera.snap(kind: .number)
        prepare()
    }

    public mutating func show(_ shape: DotShape, stage: DotStage) {
        guard shape != self.shape || stage != self.stage else { return }
        if shape != self.shape { clock = 0 }
        (self.shape, self.stage) = (shape, stage)
        prepare()
    }

    private mutating func prepare() {
        guard case .page(let text, let picture) = shape else {
            water = Self.water(on: stage)
            return
        }
        number = DotShape.number(text).layout(count: Self.numberCount)
        pictureCamera.snap(kind: picture.kind, slope: picture.slope)
        for _ in 0..<60 { pictureCamera.step(1 / 60, kind: picture.kind, tilt: picture.tilt, slope: picture.slope) }
        // The full reach of the picture on screen, so that it never moves into the words.
        let heights = (0..<24).flatMap { step in
            picture.layout(phase: Double(step) * .pi / 4, count: DotShape.count - Self.numberCount).points
                .map(pictureCamera.project).filter { abs($0.x) < 205 }.map(\.y)
        }
        let top = heights.min() ?? 0, bottom = heights.max() ?? 1
        (pictureMiddle, pictureHeight) = ((top + bottom) / 2, (bottom - top) * 1.08 + 8)
    }

    public mutating func step(_ dt: Double) {
        clock += dt
        guard case .page(_, let picture) = shape else { return }
        numberCamera.step(dt, kind: .number, tilt: 0)
        pictureCamera.step(dt, kind: picture.kind, tilt: picture.tilt, slope: picture.slope)
    }

    public var layout: DotLayout {
        guard case .page(_, let picture) = shape else { return ripples }
        let unit = stage.unit, center = stage.height / 2
        let numberScale = min(stage.numberScale, stage.numberScale * DotStage.numberHeight / (number.digitHeight ?? 1))
        let shown = picture.layout(phase: clock * picture.pageSpeed, count: DotShape.count - Self.numberCount)
        let room = stage.height - stage.pictureTop
        let scale = min(stage.pictureScale, room / pictureHeight), middle = stage.pictureTop + room / 2
        // The wave and the sheet run past both sides of the screen, however small they are.
        let across = picture == .moon ? scale : max(stage.width / 402, scale) * (picture.kind == .wave ? 1.6 : 1)
        let shownSize = max(shown.dotSize, 6.8)
        let points = number.points.map { point in
            let dot = numberCamera.project(point)
            return DotCamera.flat(x: dot.x * numberScale / unit, y: (stage.numberMiddle - center + dot.y * numberScale) / unit, depth: dot.depth)
        } + shown.points.map { point in
            let dot = pictureCamera.project(point)
            return DotCamera.flat(x: dot.x * across / unit, y: (middle - center + (dot.y - pictureMiddle) * scale) / unit, depth: dot.depth)
        }
        let pictureKey = picture == .moon ? 20000 : 10000
        return DotLayout(
            points: points,
            keys: (number.keys ?? []) + shown.points.indices.map { pictureKey + $0 },
            sizes: number.points.map { _ in number.dotSize * numberScale / unit / Self.dotSize } + shown.points.map { _ in shownSize * scale / unit / Self.dotSize },
            split: Self.numberCount,
            dotSize: Self.dotSize
        )
    }

    private static let dotSize = 6.0
}

private extension DotShape {
    var slope: Double { if case .sheet(let slope) = self { slope } else { 0 } }

    /// Faces the wave more to the front than on the activity step, so that its corners stay off the screen.
    var tilt: Double { kind == .wave ? -0.2 : 0 }

    /// Radians a second, calmer than on the activity step, because the number is what to read here.
    var pageSpeed: Double {
        switch self {
        case .wave: 0.75
        case .moon: 1.3
        default: 0.35
        }
    }
}

/// Water seen from above, where a drop falls for each answer.
private extension DotScene {
    static let pitch = (cos: cos(1.02), sin: sin(1.02))
    static let drops: [SIMD2<Double>] = [SIMD2(-80, 150), SIMD2(95, -50), SIMD2(-85, -190), SIMD2(110, 240), SIMD2(-130, 0), SIMD2(60, -230)]

    /// Units have the size that spreads the dots as evenly on any screen.
    static func waterScale(_ stage: DotStage) -> Double { (stage.width * (stage.height - DotStage.top) / (402 * 812)).squareRoot() }

    static func seen(_ spot: SIMD2<Double>, height: Double, on stage: DotStage) -> (x: Double, y: Double, z: Double) {
        let scale = waterScale(stage), middle = (stage.pictureTop / 2) / scale - 40
        let y = middle - height * pitch.cos - spot.y * pitch.sin, z = spot.y * pitch.cos - height * pitch.sin
        let near = 640 / (640 + z)
        return (spot.x * near * scale, y * near * scale, z)
    }

    /// Exactly enough evenly spaced dots to cover the page below the words.
    static func water(on stage: DotStage) -> [SIMD2<Double>] {
        let turn = SIMD2(cos(0.42), sin(0.42)), top = stage.pictureTop - stage.height / 2
        func grid(_ spacing: Double) -> [SIMD2<Double>] {
            let reach = Int(900 / spacing)
            return (-reach...reach).flatMap { column in
                (-reach...reach).compactMap { row in
                    let x = Double(column) * spacing, y = Double(row) * spacing
                    let spot = SIMD2(x * turn.x - y * turn.y, x * turn.y + y * turn.x)
                    guard spot.y > -600 else { return nil }
                    let dot = seen(spot, height: 0, on: stage)
                    return abs(dot.x) < stage.width / 2 + 15 && dot.y > top && dot.y < stage.height / 2 + 16 ? spot : nil
                }
            }
        }
        var low = 10.0, high = 60.0
        for _ in 0..<14 {
            let middle = (low + high) / 2
            if grid(middle).count >= DotShape.count { low = middle } else { high = middle }
        }
        return Array(grid(low).sorted { $0.y < $1.y }.prefix(DotShape.count))
    }

    func height(at spot: SIMD2<Double>) -> Double {
        let time = clock + 0.2, last = Int(time / 0.5), spread = stage.width / Self.waterScale(stage) / 402
        return (max(0, last - 7)...last).reduce(0) { height, drop in
            let age = time - Double(drop) * 0.5, center = Self.drops[drop % Self.drops.count]
            let distance = hypot(spot.x - center.x * spread, spot.y - center.y)
            let behind = 125 * age - distance, ring = (behind - 61.6) / 106.4
            return height + 52 * cos((behind / 112 - 0.55) * 2 * .pi) * exp(-ring * ring - age * 0.85) * min(1, age * 2.5)
        }
    }

    var ripples: DotLayout {
        let unit = stage.unit
        let points = water.map { spot in
            let height = height(at: spot), dot = Self.seen(spot, height: height, on: stage)
            // Crests are dark and large, hollows pale and small.
            let depth = min(max(0.36 - dot.z / 900 + height / 23 * 0.62, 0), 1)
            return DotCamera.flat(x: dot.x / unit, y: dot.y / unit, depth: depth)
        }
        let size = 7.2 * Self.waterScale(stage) / unit / Self.dotSize
        return DotLayout(points: points, sizes: points.map { _ in size }, dotSize: Self.dotSize)
    }
}
