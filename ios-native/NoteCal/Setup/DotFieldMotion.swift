import NoteCalKit
import SwiftUI

/// Moves the dots a frame at a time and draws them.
final class DotFieldMotion {
    struct Input: Equatable {
        var shape: DotShape
        var stepIndex: Int
        var page: Int
        var level: Double
        var rooms: [DotField.Room]
        var area: CGRect
        var floor: Double
    }

    private struct Shown {
        var room: DotField.Room
        var strength: Double
    }

    var isSettled = false

    private var input: Input?
    private var lastDate = Date.distantPast
    private var sea = DotSea(.calm)
    private var water: [DotSea.Dot] = []
    /// How much of the sea is there, and for how long. The dots that only the sea has fade with it.
    private var seaShare = 0.0, seaTime = 0.0
    /// The dots that travel between the sea and another shape. Nil once the sea has taken them in.
    private var swarm: DotSwarm?
    private var camera = DotCamera(kind: .sea)
    private var area = CGRect.zero
    private var layout = DotShape.sea(.calm).layout()
    private var sizes = Array(repeating: 5.0, count: DotShape.count)
    /// How visible and how pale each dot is.
    private var tones = Array(repeating: 1.0, count: DotShape.count), paleness = Array(repeating: 0.0, count: DotShape.count)
    private var segments = Array(repeating: 0, count: DotShape.count)
    private var tint = 0.0, ink = 0.0
    private var rooms: [String: Shown] = [:], floor = 1.0
    private var lastOffset: Double?

    private static let nutrients: [ItemMath.Nutrient] = [.protein, .fat, .carbs]
    /// One step brighter in dark, where the light mode greys almost vanish.
    private static let paleFar = Color(light: Color(.systemGray5), dark: Color(.systemGray4)), paleNear = Color(light: Color(.systemGray4), dark: Color(.systemGray3))
    /// Far dots fade toward the page, which is dark in dark mode.
    private static let farColors = nutrients.map { Color(light: $0.lightColor, dark: $0.color.mix(with: Color(.systemBackground), by: 0.35, in: .device)) }

    func advance(to date: Date, input new: Input, track: RulerTrack?, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let scale = Self.seaScale(size)
        sea.fit(halfWidth: size.width / 2 / scale)
        let dt = min(max(date.timeIntervalSince(lastDate), 0), 0.034)
        lastDate = date
        let follows = track?.step?.rawValue == new.stepIndex, offset = follows ? track?.offset : nil
        let level = follows ? track?.level ?? new.level : new.level

        if let old = input {
            if case .sea(let look) = new.shape { sea.show(look) }
            if old.shape.kind == .sea, new.shape.kind == .sea, old.stepIndex != new.stepIndex || old.page != new.page {
                sea.turnPage(forward: new.stepIndex >= old.stepIndex)
            }
            if old.shape != new.shape { change(from: old, to: new, size: size) }
        } else {
            start(new, level: level, size: size)
        }
        input = new
        guard dt > 0 else {
            water = sea.dots
            return
        }

        let isSea = new.shape.kind == .sea
        let pull = (offset ?? 0) - (lastOffset ?? offset ?? 0)
        lastOffset = offset
        if isSea || seaShare > 0 {
            sea.step(dt, pull: pull / dt, level: level)
            water = sea.dots
        }
        seaTime = isSea ? seaTime + dt : 0
        seaShare = isSea ? seaShare + (1 - seaShare) * (1 - exp(-2.6 * dt)) : seaShare < 0.01 ? 0 : seaShare * exp(-7 * dt)
        updateRooms(new, dt: dt)
        area = Self.approach(area, new.area, 1 - exp(-7 * dt))
        tint = min(max(tint + (new.shape.isInNutrientColors ? dt : -dt) / 0.42, 0), 1)
        ink = min(max(ink + (new.shape.isMeter ? dt : -dt) / 0.42, 0), 1)
        let isMoving = moveSwarm(dt, isSea: isSea, size: size)
        isSettled = !isSea && !isMoving && seaShare == 0 && camera.isSettled && area == new.area
            && tint == (new.shape.isInNutrientColors ? 1 : 0) && ink == (new.shape.isMeter ? 1 : 0)
    }

    /// The first frame shows everything in place.
    private func start(_ new: Input, level: Double, size: CGSize) {
        area = new.area
        floor = new.floor
        rooms = Dictionary(new.rooms.map { ($0.id, Shown(room: $0, strength: 1)) }) { _, last in last }
        (tint, ink) = (new.shape.isInNutrientColors ? 1 : 0, new.shape.isMeter ? 1 : 0)
        camera = DotCamera(kind: new.shape.kind)
        if case .sea(let look) = new.shape {
            sea = DotSea(look, halfWidth: size.width / 2 / Self.seaScale(size), level: level)
            (seaShare, seaTime) = (1, 9)
        } else {
            layout = new.shape.layout()
            swarm = DotSwarm(points: layout.points, kind: new.shape.kind)
            for dot in tones.indices { arrive(dot, ease: 1) }
        }
    }

    private func change(from old: Input, to new: Input, size: CGSize) {
        layout = new.shape.layout()
        guard new.shape.kind != old.shape.kind else {
            if new.shape.kind != .sea { swarm?.move(to: layout.points, kind: new.shape.kind) }
            return
        }
        if swarm == nil {
            // From here the dots live in the space of the new shape, exactly where they are now.
            area = new.area
            swarm = DotSwarm(points: seaPoints(size), kind: .sea)
            camera = DotCamera(kind: .sea)
            for dot in tones.indices {
                sizes[dot] = seaSize(dot, size)
                tones[dot] = seaTone(dot, size)
                paleness[dot] = 0
            }
        }
        if old.stepIndex != new.stepIndex { camera.turn(forward: new.stepIndex > old.stepIndex) }
        swarm?.move(to: new.shape.kind == .sea ? seaPoints(size) : layout.points, kind: new.shape.kind)
    }

    private func moveSwarm(_ dt: Double, isSea: Bool, size: CGSize) -> Bool {
        guard swarm != nil else { return false }
        if isSea { swarm?.update(points: seaPoints(size)) }
        swarm?.step(dt)
        camera.step(dt, kind: swarm!.kind)
        if isSea, seaTime > 1.6 {
            swarm = nil
            return true
        }
        let ease = 1 - exp(-7 * dt)
        var isFading = false
        for dot in tones.indices {
            if isSea {
                let index = swarm!.targetIndex[dot]
                sizes[dot] += (seaSize(index, size) - sizes[dot]) * ease
                tones[dot] += (seaTone(index, size) - tones[dot]) * ease
                paleness[dot] -= paleness[dot] * ease
            } else if arrive(dot, ease: ease) {
                isFading = true
            }
        }
        return isFading || !swarm!.isSettled
    }

    /// Whether the dot still has some way to go.
    @discardableResult private func arrive(_ dot: Int, ease: Double) -> Bool {
        let index = swarm!.targetIndex[dot]
        let tone = layout.isHidden?[index] == true ? 0 : 1.0, pale = layout.isPale?[index] == true ? 1 : 0.0
        let gap = max(abs(tone - tones[dot]), abs(pale - paleness[dot]))
        sizes[dot] += (layout.dotSize - sizes[dot]) * ease
        tones[dot] += (tone - tones[dot]) * ease
        paleness[dot] += (pale - paleness[dot]) * ease
        if let own = layout.segments { segments[dot] = own[index] }
        return gap > 0.01
    }

    private func updateRooms(_ new: Input, dt: Double) {
        let ease = 1 - exp(-8 * dt)
        floor += (new.floor - floor) * ease
        let current = Dictionary(new.rooms.map { ($0.id, $0) }) { _, last in last }
        for (id, room) in current where rooms[id] == nil { rooms[id] = Shown(room: room, strength: 0) }
        for (id, var shown) in rooms {
            if let room = current[id] {
                shown.room.frame = Self.approach(shown.room.frame, room.frame, ease)
                shown.room.dim += (room.dim - shown.room.dim) * ease
            }
            shown.strength += ((current[id] == nil ? 0 : 1) - shown.strength) * ease
            rooms[id] = current[id] == nil && shown.strength < 0.01 ? nil : shown
        }
    }

    private static func seaScale(_ size: CGSize) -> Double { max(size.width / 402, size.height / 874) }

    private static func seaPlace(_ dot: DotSea.Dot, _ size: CGSize) -> CGPoint {
        let scale = seaScale(size)
        return CGPoint(x: size.width / 2 + dot.x * scale, y: size.height * 0.4256 + dot.y * scale)
    }

    private var unit: Double { max(DotField.scale(in: area.size), 0.01) }

    /// The dots of the sea in the space of the other shapes.
    private func seaPoints(_ size: CGSize) -> [SIMD3<Double>] {
        water.prefix(DotShape.count).map { dot in
            let place = Self.seaPlace(dot, size)
            return DotCamera.flat(x: (place.x - area.midX) / unit, y: (place.y - area.midY) / unit, depth: dot.depth)
        }
    }

    private func seaSize(_ index: Int, _ size: CGSize) -> Double {
        water[index].size * Self.seaScale(size) / unit / (0.58 + 0.46 * water[index].depth)
    }

    private func seaTone(_ index: Int, _ size: CGSize) -> Double {
        water[index].tone * visibility(at: Self.seaPlace(water[index], size), size)
    }

    /// Dots dim behind words and controls, but the sea never ends.
    private func visibility(at point: CGPoint, _ size: CGSize) -> Double {
        let scale = Self.seaScale(size)
        var visible = 1 - (1 - floor) * Self.smooth((point.y - size.height + 314 * scale) / (190 * scale))
        for shown in rooms.values {
            let frame = shown.room.frame
            let x = abs(point.x - frame.midX) / max(frame.width / 2, 1), y = abs(point.y - frame.midY) / max(frame.height / 2, 1)
            guard x < 1.5, y < 1.5 else { continue }
            let distance = (x * x * x * x + y * y * y * y).squareRoot().squareRoot()
            let open = shown.room.dim + (1 - shown.room.dim) * Self.smooth(distance * 1.6 - 1.4)
            visible *= 1 - (1 - open) * shown.strength
        }
        return visible
    }

    private static func smooth(_ value: Double) -> Double {
        let value = min(max(value, 0), 1)
        return value * value * (3 - 2 * value)
    }

    private static func approach(_ from: CGRect, _ to: CGRect, _ ease: Double) -> CGRect {
        let next = CGRect(x: from.minX + (to.minX - from.minX) * ease, y: from.minY + (to.minY - from.minY) * ease,
                          width: from.width + (to.width - from.width) * ease, height: from.height + (to.height - from.height) * ease)
        let gap = max(abs(next.minX - to.minX), abs(next.minY - to.minY), abs(next.width - to.width), abs(next.height - to.height))
        return gap < 0.05 ? to : next
    }

    func draw(in context: GraphicsContext, size: CGSize) {
        drawSea(in: context, size: size)
        if swarm != nil { drawSwarm(in: context) }
    }

    /// Every dot is one step of the text color, from invisible to solid, so one fill per step is enough.
    private func drawSea(in context: GraphicsContext, size: CGSize) {
        guard seaShare > 0 else { return }
        let steps = 48, scale = Self.seaScale(size), isWhole = seaShare > 0.99, far = Self.farInk(context)
        var paths = Array(repeating: Path(), count: steps + 1)
        for index in (swarm == nil ? 0 : min(DotShape.count, water.count))..<water.count {
            let dot = water[index]
            guard dot.tone > 0.01 else { continue }
            let place = Self.seaPlace(dot, size), diameter = dot.size * scale
            guard place.x > -10, place.x < size.width + 10, place.y > -10, place.y < size.height + 10 else { continue }
            let share = isWhole ? 1 : Self.smooth(seaShare * 1.7 - (1 - dot.depth) * 0.7)
            let shade = dot.tone * visibility(at: place, size) * share * (far + (1 - far) * dot.depth)
            let step = Int((shade * Double(steps)).rounded())
            if step > 0 { paths[step].addEllipse(in: CGRect(x: place.x - diameter / 2, y: place.y - diameter / 2, width: diameter, height: diameter)) }
        }
        for (step, path) in paths.enumerated() where !path.isEmpty {
            context.fill(path, with: .color(.primary.opacity(Double(step) / Double(steps))))
        }
    }

    /// `systemGray2` as a share of the text color.
    private static func farInk(_ context: GraphicsContext) -> Double { context.environment.colorScheme == .dark ? 0.39 : 0.27 }

    private struct Shade: Hashable {
        var depth: Int, tone: Int, pale: Int, segment: Int
    }

    private func drawSwarm(in context: GraphicsContext) {
        let shades = 11.0, colors = tint > 0
        var paths: [Shade: Path] = [:]
        for (dot, position) in swarm!.positions.enumerated() where tones[dot] > 0.02 {
            let point = camera.project(position)
            let diameter = sizes[dot] * (0.58 + 0.46 * point.depth) * unit
            let shade = Shade(depth: Int((point.depth * shades).rounded()), tone: Int((tones[dot] * 12).rounded()), pale: Int((paleness[dot] * 6).rounded()), segment: colors ? segments[dot] : 0)
            paths[shade, default: Path()].addEllipse(in: CGRect(x: area.midX + point.x * unit - diameter / 2, y: area.midY + point.y * unit - diameter / 2, width: diameter, height: diameter))
        }
        let blend = Self.smooth(tint)
        // Far shades first, so near dots cover them.
        for (shade, path) in paths.sorted(by: { $0.key.depth < $1.key.depth }) {
            let depth = Double(shade.depth) / shades
            var color = Color(.systemGray2).mix(with: .primary, by: depth + (1 - depth) * 0.55 * ink, in: .device)
            if shade.pale > 0 { color = color.mix(with: Self.paleFar.mix(with: Self.paleNear, by: depth, in: .device), by: Double(shade.pale) / 6, in: .device) }
            if colors { color = color.mix(with: Self.farColors[shade.segment].mix(with: Self.nutrients[shade.segment].color, by: depth, in: .device), by: blend, in: .device) }
            context.fill(path, with: .color(color.opacity(Double(shade.tone) / 12)))
        }
    }
}

private extension DotShape {
    var isInNutrientColors: Bool { if case .ring = self { true } else { false } }
    var isMeter: Bool { if case .meter = self { true } else { false } }
}
