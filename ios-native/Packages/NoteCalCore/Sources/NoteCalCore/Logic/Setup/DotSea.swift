import Foundation

/// Water made of dots that reaches past every edge of the screen, seen in 3D. Units are points on a 402 pt wide screen.
public struct DotSea: Sendable {
    public struct Look: Equatable, Sendable {
        enum Motion: Sendable { case ripples, whirl, swell }

        var motion = Motion.ripples
        var amplitude = 25.0, speed = 0.55
        /// What each level of the ruler adds, so the water grows under the finger.
        var levelAmplitude = 0.0, levelSpeed = 0.0
        /// How dark the dots are, and how much darker the crests.
        var base = 0.13, crest = 0.6
        /// Whether a soft light sweeps across.
        var glow = 1.0
        /// How far away the dots fade out.
        var reach = 700.0
        /// Falls from left to right when positive.
        var slope = 0.0
        /// Looks across the water instead of down on it.
        var isLow = false
        /// How far below the middle the water lies.
        var drop = 0.0
        /// Whether a ring runs outward when the page changes.
        var sendsRing = false
    }

    public struct Dot: Sendable {
        /// From the middle of the water.
        public var x: Double, y: Double
        /// 0 far, 1 near.
        public var depth: Double
        public var size: Double
        /// How visible the dot is, from 0 to 1.
        public var tone: Double
    }

    private struct Place { var x: Double, z: Double, share: Double }

    public static let halfWidth = 201.0
    private static let column = 21.0
    /// The pattern repeats every four columns, so moving by this much back is never seen.
    private static let repeats = 4 * column

    private var look: Look
    private var places: [Place]
    private var width: Double
    private var phase = 1.2, clock = 0.0, speed: Double
    private var ripples: Double, whirl: Double, swell: Double
    private var amplitude: Double, base: Double, crest: Double, glow: Double, reach: Double, slope: Double
    private var pitch: Spring, drop: Spring, turn = Spring(), push = 0.0
    private var sinceCrossing = 9.0, rings: [Double] = []
    private var pull = 0.0, drift = 0.0, pan = 0.0, stir = 0.0

    public init(_ look: Look, halfWidth: Double = halfWidth, level: Double = 0) {
        self.look = look
        width = halfWidth
        places = Self.places(halfWidth: halfWidth)
        (ripples, whirl, swell) = Self.weights(look)
        (amplitude, speed) = (look.amplitude + level * look.levelAmplitude, look.speed + level * look.levelSpeed)
        (base, crest, glow, reach, slope) = (look.base, look.crest, look.glow, look.reach, look.slope)
        (pitch, drop) = (Spring(Self.pitch(look)), Spring(look.drop))
    }

    public mutating func fit(halfWidth: Double) {
        guard abs(halfWidth - width) > 0.5 else { return }
        width = halfWidth
        places = Self.places(halfWidth: halfWidth)
    }

    public mutating func show(_ look: Look) { self.look = look }

    /// A new page: a small turn of the view, and a wave that crosses or a ring that spreads.
    public mutating func turnPage(forward: Bool) {
        push = forward ? 0.1 : -0.1
        if look.sendsRing { rings = [0] + rings.prefix(3) } else if sinceCrossing > 2.4 { sinceCrossing = 0 }
    }

    /// `pull` is the speed of the ruler in points a second. The water only eases toward it, so ticks and stops never show.
    public mutating func step(_ dt: Double, pull ruler: Double = 0, level: Double = 0) {
        let dt = min(max(dt, 0), 0.034)
        clock += dt
        sinceCrossing += dt
        rings = rings.map { $0 + dt }.filter { $0 < 4 }

        func approach(_ value: inout Double, _ target: Double, _ rate: Double) { value += (target - value) * (1 - exp(-rate * dt)) }
        approach(&speed, look.speed + level * look.levelSpeed, 3)
        approach(&amplitude, look.amplitude + level * look.levelAmplitude, 3.6)
        let weights = Self.weights(look)
        approach(&ripples, weights.ripples, 3.4)
        approach(&whirl, weights.whirl, 3.4)
        approach(&swell, weights.swell, 3.4)
        approach(&base, look.base, 3.4)
        approach(&crest, look.crest, 3.4)
        approach(&glow, look.glow, 3.4)
        approach(&reach, look.reach, 3.4)
        approach(&slope, look.slope, 3.4)
        phase += speed * dt
        pitch.step(dt, to: Self.pitch(look), stiffness: 40, damping: 12.6)
        drop.step(dt, to: look.drop, stiffness: 60, damping: 15.5)
        push *= exp(-5 * dt)
        turn.step(dt, to: push, stiffness: 38, damping: 12.3)

        approach(&pull, ruler, 14)
        approach(&drift, -130 * tanh(pull * 0.22 / 130), 5.5)
        pan += drift * dt
        if abs(pan) > Self.repeats / 2 { pan -= pan < 0 ? -Self.repeats : Self.repeats }
        let busy = min(abs(drift) / 110, 1)
        approach(&stir, busy, busy > stir ? 3.2 : 1.6)
    }

    /// The first `DotShape.count` dots can become another shape.
    public var dots: [Dot] {
        let yaw = 0.12 + turn.value + sin(clock * 0.8) * 0.035
        let (yawX, yawY) = (cos(yaw), sin(yaw)), (pitchX, pitchY) = (cos(pitch.value), sin(pitch.value))
        let time = phase * 1.7, sweep = (time * 95 + 370).truncatingRemainder(dividingBy: 1300)
        let light = glow * smooth(sweep / 160) * smooth((1300 - sweep) / 160)
        let crossing = exp(-sinceCrossing * 0.7), height = amplitude * (1 + stir * 0.28)
        return places.map { place in
            let x = place.x + pan, z = place.z
            let fromSide = hypot(x + 330, z * 1.15), fromMiddle = hypot(x, z - 40)
            var wave = 0.0
            if ripples > 0.002 { wave += ripples * sin(fromSide * 0.036 - time * 1.25) * min(max(1.15 - fromSide / 1300, 0.5), 1) }
            if swell > 0.002 { wave += swell * (0.62 * sin(x * 0.021 + z * 0.01 - time) + 0.38 * cos(z * 0.022 - x * 0.006 + time * 0.7)) }
            if whirl > 0.002 {
                let arm = sin(fromMiddle * 0.034 + time * 1.9 - 2 * atan2(z - 40, x))
                wave += whirl * (arm * smooth(fromMiddle / 90) * min(max(1.2 - fromMiddle / 1100, 0.4), 1) - 0.75 * hill(fromMiddle, 130))
            }
            var lift = crossing > 0.002 ? hill(fromSide - sinceCrossing * 620, 62) * crossing : 0
            for ring in rings { lift += smooth(ring * 4) * hill(fromMiddle - 30 - ring * 290, 48) * exp(-ring * 1.1) }

            let top = smooth((wave + 0.55) / 1.5), beam = light * hill(x + z * 0.35 + 560 - sweep, 150)
            let far = exp(-pow(max(z, 0) / reach, 1.6))
            let tone = (base + (crest + beam * 0.34 + stir * 0.1) * top + lift * 0.3) * far * place.share
            let size = pow(min(max(640 / (640 + z * 0.85), 0.3), 1.55), 0.8) * (1 + beam * 0.2)

            let up = -wave * height - lift * 20 + 190 * slope * tanh(x / 200)
            let turned = z * yawX - x * yawY, seenY = up * pitchX - turned * pitchY, seenZ = up * pitchY + turned * pitchX
            guard seenZ > -600 else { return Dot(x: 0, y: 0, depth: 0, size: 0, tone: 0) }
            let scale = 640 / (640 + seenZ), depth = min(max(0.62 - seenZ / 420, 0), 1)
            return Dot(x: (x * yawX + z * yawY) * scale, y: seenY * scale + drop.value, depth: depth, size: size * 5 * (0.58 + 0.46 * depth), tone: min(max(tone, 0), 1))
        }
    }

    private static func weights(_ look: Look) -> (ripples: Double, whirl: Double, swell: Double) {
        (look.motion == .ripples ? 1 : 0, look.motion == .whirl ? 1 : 0, look.motion == .swell ? 1 : 0)
    }

    private static func pitch(_ look: Look) -> Double { look.isLow ? 0.44 : 0.72 }

    /// Rows get wider and further apart with distance, and there two of three columns melt out, so the far water never looks crowded.
    private static func places(halfWidth: Double) -> [Place] {
        var places: [Place] = [], z = -470.0
        while z < 1500 {
            let half = halfWidth * (640 + z * (z < 0 ? 0.7 : 1)) / 640 + abs(z) * 0.24 + 95, columns = Int(half / column)
            for index in -columns...columns {
                let share = !index.isMultiple(of: 2) ? 1 - smooth((z - 200) / 260) : !index.isMultiple(of: 4) ? 1 - smooth((z - 760) / 340) : 1
                if share > 0.02 { places.append(Place(x: Double(index) * column, z: z, share: share)) }
            }
            z += 17 * (1 + max(z, 0) / 380)
        }
        return places.sorted { ($0.share == 1 ? 0 : 1, hypot($0.x, $0.z)) < ($1.share == 1 ? 0 : 1, hypot($1.x, $1.z)) }
    }
}

private func smooth(_ value: Double) -> Double {
    let value = min(max(value, 0), 1)
    return value * value * (3 - 2 * value)
}

private func hill(_ distance: Double, _ width: Double) -> Double {
    let share = distance / width
    return abs(share) > 4 ? 0 : exp(-share * share)
}
