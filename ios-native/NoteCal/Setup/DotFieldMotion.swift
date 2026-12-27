import NoteCalKit
import SwiftUI

/// Moves the dots a frame at a time and draws them.
final class DotFieldMotion {
    struct Input: Equatable {
        var shape: DotShape
        var stepIndex: Int
        var tilt: Double
        var staggers: Bool
        var waveSpeed: Double
        var stage: DotStage?
    }

    var isSettled = false

    private var input: Input?
    private var swarm = DotSwarm(points: [], kind: .globe)
    private var camera = DotCamera()
    private var lastDate = Date.distantPast
    private var dotSize = Spring(), amplitude = Spring(), slope = Spring()
    /// 1 while the sheet fills the space, 0 for shapes that keep their proportions.
    private var fill = Spring()
    /// Steps have dot areas of different heights, so the center glides from one to the next.
    private var height = Spring()
    /// The calculation pages, which draw more than one shape at a time.
    private var scene: DotScene?
    private var sizes = Array(repeating: 1.0, count: DotShape.count), sizeTargets: [Double]?
    private var isReframing = false
    /// How pale each dot is, and how dark the ring in one color is.
    private var paleness = Array(repeating: 0.0, count: DotShape.count), isPale: [Bool]?
    private var ink = 0.0
    private var phase = 0.0, tint = 0.0
    private var segments = Array(repeating: 0, count: DotShape.count)

    private static let shades = 12, tones = 7
    private static let nutrients: [ItemMath.Nutrient] = [.protein, .fat, .carbs]
    /// One step brighter in dark, where the light mode greys almost vanish in a sheet.
    private static let paleFar = Color(light: Color(.systemGray5), dark: Color(.systemGray4)), paleNear = Color(light: Color(.systemGray4), dark: Color(.systemGray3))
    /// Far dots fade toward the page, which is dark in dark mode.
    private static let farColors = nutrients.map { Color(light: $0.lightColor, dark: $0.color.mix(with: Color(.systemBackground), by: 0.35, in: .device)) }

    func advance(to date: Date, input new: Input, size: CGSize) {
        if let input, (input.stage == nil) != (new.stage == nil) { isReframing = true }
        if isReframing, size.height != height.target { reframe(to: size) }
        height.target = size.height
        if let old = input {
            if old.shape != new.shape || old.stepIndex != new.stepIndex { change(from: old, to: new) }
        } else {
            start(new)
            height = Spring(size.height)
        }
        if let stage = new.stage { scene?.show(new.shape, stage: stage) }
        input = new

        let dt = min(max(date.timeIntervalSince(lastDate), 0), 0.034)
        lastDate = date
        guard dt > 0 else { return }
        switch new.shape {
        case .wave(let height):
            amplitude.target = height
            amplitude.step(dt, stiffness: 30, damping: 11)
            phase += new.waveSpeed * dt
            swarm.update(points: DotShape.wave(amplitude: amplitude.value).layout(phase: phase).points)
        case .sheet(let fall):
            slope.target = fall
            slope.step(dt, stiffness: 30, damping: 11)
            phase += new.waveSpeed * dt
            swarm.update(points: DotShape.sheet(slope: slope.value).layout(phase: phase).points)
        case .reading, .page:
            scene?.step(dt)
            if let layout = scene?.layout { swarm.update(points: layout.points) }
        default: break
        }
        let ease = 1 - exp(-7 * dt)
        var isFading = false
        for dot in sizes.indices {
            sizes[dot] += ((sizeTargets?[swarm.targetIndex[dot]] ?? 1) - sizes[dot]) * ease
            let change = (isPale?[swarm.targetIndex[dot]] == true ? 1 : 0) - paleness[dot]
            paleness[dot] += change * ease
            isFading = isFading || abs(change) > 0.01
        }
        dotSize.step(dt, stiffness: 60, damping: 15.5)
        fill.target = new.shape.kind == .sheet ? 1 : 0
        fill.step(dt, stiffness: 60, damping: 15.5)
        height.step(dt, stiffness: 60, damping: 15.5)
        tint = min(max(tint + (new.shape.isInNutrientColors ? dt : -dt) / 0.42, 0), 1)
        ink = min(max(ink + (new.shape.isMeter ? dt : -dt) / 0.42, 0), 1)
        isFading = isFading || tint != (new.shape.isInNutrientColors ? 1 : 0) || ink != (new.shape.isMeter ? 1 : 0)
        swarm.step(dt)
        camera.step(dt, kind: new.shape.kind, tilt: new.tilt, slope: slope.target)
        isSettled = new.shape.kind != .scene && swarm.isSettled && camera.isSettled && height.isResting && !isFading
    }

    /// The calculation pages have a taller area. Without this the dots would grow over the caption as it fades, or glide out at the top.
    private func reframe(to size: CGSize) {
        let old = Self.unit(width: size.width, height: height.value), new = Self.unit(width: size.width, height: size.height)
        swarm.reframe(scale: old / new, down: (height.value - size.height) / 2 / new)
        for dot in sizes.indices { sizes[dot] *= old / new }
        height = Spring(size.height)
        isReframing = false
    }

    private static func unit(width: Double, height: Double) -> Double {
        min(width / 402, height / 420)
    }

    private func start(_ new: Input) {
        // A still page shows its first drops halfway.
        scene = new.stage.map { DotScene(new.shape, stage: $0, clock: 1.75) }
        let layout = scene?.layout ?? new.shape.layout(), kind = new.shape.kind
        sizeTargets = layout.sizes
        sizes = layout.sizes ?? sizes
        isPale = layout.isPale
        paleness = layout.isPale?.map { $0 ? 1 : 0 } ?? paleness
        swarm = DotSwarm(points: layout.points, keys: layout.keys, kind: kind)
        dotSize = Spring(layout.dotSize)
        fill = Spring(kind == .sheet ? 1 : 0)
        tint = new.shape.isInNutrientColors ? 1 : 0
        ink = new.shape.isMeter ? 1 : 0
        startSprings(new.shape)
        camera.snap(kind: kind, slope: slope.value)
        if let segments = layout.segments { self.segments = segments }
        // The first frame shows the shape in place.
        lastDate = .distantFuture
    }

    private func startSprings(_ shape: DotShape) {
        switch shape {
        case .wave(let height): amplitude = Spring(height)
        case .sheet(let fall): slope = Spring(fall)
        default: break
        }
    }

    private func change(from old: Input, to new: Input) {
        let isNewStep = old.stepIndex != new.stepIndex, kind = new.shape.kind
        if isNewStep, kind != .scene { camera.turn(forward: new.stepIndex > old.stepIndex) }
        if kind == old.shape.kind, kind == .wave || kind == .sheet { return }
        if old.shape.kind == .globe, kind != .globe {
            let spin = camera.takeSpin()
            swarm.rotate(by: spin.angle, speed: spin.speed)
        }
        startSprings(new.shape)
        if let stage = new.stage {
            scene = scene ?? DotScene(new.shape, stage: stage)
            scene?.show(new.shape, stage: stage)
        } else {
            scene = nil
        }
        let layout = scene?.layout ?? new.shape.layout(phase: phase)
        sizeTargets = layout.sizes
        isPale = layout.isPale
        swarm.move(to: layout.points, keys: layout.keys, kind: kind, staggered: isNewStep || new.staggers, split: layout.split)
        dotSize.target = layout.dotSize
        if let segments = layout.segments { self.segments = swarm.targetIndex.map { segments[$0] } }
    }

    func draw(in context: GraphicsContext, size: CGSize) {
        let width = size.width / 402
        let scale = min(width, (height.value - 28 * fill.value) / (420 + 100 * fill.value))
        guard scale > 0 else { return }
        let across = scale + (width - scale) * fill.value
        let colors = tint > 0 ? Self.nutrients.count : 1
        var paths = Array(repeating: Path(), count: Self.shades * Self.tones * colors)
        for (dot, position) in swarm.positions.enumerated() {
            let point = camera.project(position)
            let diameter = dotSize.value * sizes[dot] * (0.58 + 0.46 * point.depth) * scale
            let shade = Int((point.depth * Double(Self.shades - 1)).rounded())
            let tone = Int((paleness[dot] * Double(Self.tones - 1)).rounded())
            paths[(shade * Self.tones + tone) * colors + (colors > 1 ? segments[dot] : 0)].addEllipse(in: CGRect(
                x: size.width / 2 + point.x * across - diameter / 2,
                y: height.value / 2 + point.y * scale - diameter / 2,
                width: diameter,
                height: diameter
            ))
        }
        let blend = tint * tint * (3 - 2 * tint)
        // Far shades first, so near dots cover them.
        for (index, path) in paths.enumerated() where !path.isEmpty {
            let tone = Double(index / colors % Self.tones) / Double(Self.tones - 1)
            let depth = Double(index / colors / Self.tones) / Double(Self.shades - 1)
            var color = Color(.systemGray2).mix(with: .primary, by: depth + (1 - depth) * 0.55 * ink, in: .device)
            if tone > 0 { color = color.mix(with: Self.paleFar.mix(with: Self.paleNear, by: depth, in: .device), by: tone, in: .device) }
            if colors > 1 {
                let segment = index % colors
                color = color.mix(with: Self.farColors[segment].mix(with: Self.nutrients[segment].color, by: depth, in: .device), by: blend, in: .device)
            }
            context.fill(path, with: .color(color))
        }
    }
}

private extension DotShape {
    var isInNutrientColors: Bool { if case .ring = self { true } else { false } }
    var isMeter: Bool { if case .meter = self { true } else { false } }
}

private struct Spring {
    var value: Double
    var target: Double
    private var velocity = 0.0

    init(_ value: Double = 0) { (self.value, target) = (value, value) }

    var isResting: Bool { abs(target - value) < 0.1 && abs(velocity) < 0.1 }

    mutating func step(_ dt: Double, stiffness: Double, damping: Double) {
        velocity += ((target - value) * stiffness - velocity * damping) * dt
        value += velocity * dt
    }
}
