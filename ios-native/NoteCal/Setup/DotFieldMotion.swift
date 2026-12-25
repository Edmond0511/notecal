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
    }

    var isSettled = false

    private var input: Input?
    private var swarm = DotSwarm(points: [], kind: .globe)
    private var camera = DotCamera()
    private var lastDate = Date.distantPast
    private var dotSize = Spring(), amplitude = Spring(), slope = Spring()
    private var phase = 0.0, tint = 0.0
    private var segments = Array(repeating: 0, count: DotShape.count)

    private static let shades = 12
    private static let nutrients: [ItemMath.Nutrient] = [.protein, .fat, .carbs]

    func advance(to date: Date, input new: Input) {
        if let old = input {
            if old.shape != new.shape || old.stepIndex != new.stepIndex { change(from: old, to: new) }
        } else {
            start(new)
        }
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
        case .tube(let tilt):
            slope.target = tilt
            slope.step(dt, stiffness: 30, damping: 11)
            phase += new.waveSpeed * dt
            swarm.update(points: DotShape.tube(slope: slope.value).layout(phase: phase).points)
        default: break
        }
        dotSize.step(dt, stiffness: 60, damping: 15.5)
        tint = min(max(tint + (new.shape.kind == .ring ? dt : -dt) / 0.42, 0), 1)
        swarm.step(dt)
        camera.step(dt, kind: new.shape.kind, tilt: new.tilt)
        isSettled = swarm.isSettled && camera.isSettled
    }

    private func start(_ new: Input) {
        let layout = new.shape.layout(), kind = new.shape.kind
        swarm = DotSwarm(points: layout.points, keys: layout.keys, kind: kind)
        camera.snap(kind: kind)
        dotSize = Spring(layout.dotSize)
        tint = kind == .ring ? 1 : 0
        startSprings(new.shape)
        if let segments = layout.segments { self.segments = segments }
        // The first frame shows the shape in place.
        lastDate = .distantFuture
    }

    private func startSprings(_ shape: DotShape) {
        switch shape {
        case .wave(let height): amplitude = Spring(height)
        case .tube(let tilt): slope = Spring(tilt)
        default: break
        }
    }

    private func change(from old: Input, to new: Input) {
        let isNewStep = old.stepIndex != new.stepIndex, kind = new.shape.kind
        if isNewStep { camera.turn(forward: new.stepIndex > old.stepIndex) }
        if kind == old.shape.kind, kind == .wave || kind == .tube { return }
        if old.shape.kind == .globe, kind != .globe {
            let spin = camera.takeSpin()
            swarm.rotate(by: spin.angle, speed: spin.speed)
        }
        startSprings(new.shape)
        let layout = new.shape.layout(phase: phase)
        swarm.move(to: layout.points, keys: layout.keys, kind: kind, staggered: isNewStep || new.staggers)
        dotSize.target = layout.dotSize
        if let segments = layout.segments { self.segments = swarm.targetIndex.map { segments[$0] } }
    }

    func draw(in context: GraphicsContext, size: CGSize, bleed: Double) {
        let scale = min((size.width - 2 * bleed) / 402, (size.height - 2 * bleed) / 420)
        guard scale > 0 else { return }
        let colors = tint > 0 ? Self.nutrients.count : 1
        var paths = Array(repeating: Path(), count: Self.shades * colors)
        for (dot, position) in swarm.positions.enumerated() {
            let point = camera.project(position)
            let diameter = dotSize.value * (0.58 + 0.46 * point.depth) * scale
            let shade = Int((point.depth * Double(Self.shades - 1)).rounded())
            paths[shade * colors + (colors > 1 ? segments[dot] : 0)].addEllipse(in: CGRect(
                x: size.width / 2 + point.x * scale - diameter / 2,
                y: size.height / 2 + point.y * scale - diameter / 2,
                width: diameter,
                height: diameter
            ))
        }
        let blend = tint * tint * (3 - 2 * tint)
        // Far shades first, so near dots cover them.
        for (index, path) in paths.enumerated() where !path.isEmpty {
            let depth = Double(index / colors) / Double(Self.shades - 1)
            var color = Color(.systemGray2).mix(with: .primary, by: depth, in: .device)
            if colors > 1 {
                let nutrient = Self.nutrients[index % colors]
                color = color.mix(with: nutrient.lightColor.mix(with: nutrient.color, by: depth, in: .device), by: blend, in: .device)
            }
            context.fill(path, with: .color(color))
        }
    }
}

private struct Spring {
    var value: Double
    var target: Double
    private var velocity = 0.0

    init(_ value: Double = 0) { (self.value, target) = (value, value) }

    mutating func step(_ dt: Double, stiffness: Double, damping: Double) {
        velocity += ((target - value) * stiffness - velocity * damping) * dt
        value += velocity * dt
    }
}
