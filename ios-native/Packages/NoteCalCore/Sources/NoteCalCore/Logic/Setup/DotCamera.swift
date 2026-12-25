import Foundation

/// Turns the dots in 3D and projects them onto the screen.
public struct DotCamera: Sendable {
    public private(set) var isSettled = false

    private var yaw = Spring(), pitch = Spring(), lift = Spring()
    private var turning = Spring(), drag = Spring(), spinSpeed = Spring(), sway = Spring()
    private var push = 0.0, spin = 0.0, clock = 0.0, sinceChange = 0.0
    private var coast: Coast?
    private var kind = DotSwarm.Kind.symbol
    private var yawAxis = SIMD2(1.0, 0.0), pitchAxis = SIMD2(1.0, 0.0)

    public init() {
        snap(kind: .symbol)
        sway.value = 1
        isSettled = false
    }

    public mutating func turn(forward: Bool) {
        // The angle follows this fading push, so it leaves from rest and peaks near 0.38 rad.
        push = forward ? 1.28 : -1.28
        sinceChange = 0
        isSettled = false
    }

    public mutating func step(_ dt: Double, kind: DotSwarm.Kind, tilt: Double) {
        let dt = min(max(dt, 0), 0.034)
        if kind != self.kind { sinceChange = 0 }
        if kind == .globe { coast = nil } else if self.kind == .globe { coast = Coast(from: spin, speed: spinSpeed.value) }
        self.kind = kind
        clock += dt
        sinceChange += dt

        let pose = Self.pose(kind)
        yaw.step(dt, to: pose.yaw, stiffness: 40, damping: 12.6)
        pitch.step(dt, to: pose.pitch, stiffness: 40, damping: 12.6)
        lift.step(dt, to: pose.lift, stiffness: 40, damping: 12.6)
        push = abs(push) < 0.001 ? 0 : push * exp(-5 * dt)
        turning.step(dt, to: push, stiffness: 38, damping: 12.3)
        drag.step(dt, to: tilt, stiffness: 60, damping: 15.5)
        // The sway fades after 5 s so the view can stop its clock.
        let sways = kind == .globe || kind == .wave || sinceChange < 5
        sway.step(dt, to: sways ? 1 : 0, stiffness: 5, damping: 4.6)

        if kind == .globe {
            spinSpeed.step(dt, to: 3.4, stiffness: 30, damping: 11)
            spin += spinSpeed.value * dt
        } else if var coast {
            coast.time += dt
            let isDone = coast.time >= coast.duration
            (spin, spinSpeed) = isDone ? (0, Spring()) : (coast.now.angle, Spring(coast.now.speed))
            self.coast = isDone ? nil : coast
        }
        aim()
        isSettled = sway.value == 0 && coast == nil && kind != .globe && push == 0
            && yaw.isResting && pitch.isResting && lift.isResting && turning.isResting && drag.isResting
    }

    public mutating func snap(kind: DotSwarm.Kind) {
        let pose = Self.pose(kind)
        self.kind = kind
        (yaw, pitch, lift) = (Spring(pose.yaw), Spring(pose.pitch), Spring(pose.lift))
        (turning, drag, spinSpeed, sway) = (Spring(), Spring(), Spring(), Spring())
        (push, spin, clock, sinceChange, coast) = (0, 0, 0, 0, nil)
        aim()
        isSettled = true
    }

    public func project(_ point: SIMD3<Double>) -> (x: Double, y: Double, depth: Double) {
        let x = point.x * yawAxis.x + point.z * yawAxis.y
        let turned = point.z * yawAxis.x - point.x * yawAxis.y
        let y = point.y * pitchAxis.x - turned * pitchAxis.y
        let z = point.y * pitchAxis.y + turned * pitchAxis.x
        let scale = 640 / (640 + z)
        return (x * scale, y * scale, min(max((52 + lift.value - z) / 21 / 4, 0), 1))
    }

    private mutating func aim() {
        let angle = yaw.value + turning.value + drag.value + spin
            + sin(clock * 0.8) * 0.12 * sway.value
        yawAxis = SIMD2(cos(angle), sin(angle))
        pitchAxis = SIMD2(cos(pitch.value), sin(pitch.value))
    }

    private static func pose(_ kind: DotSwarm.Kind) -> (yaw: Double, pitch: Double, lift: Double) {
        switch kind {
        case .symbol, .number: (0.09, 0.1, 24)
        case .wave: (0.5, 0.6, 0)
        case .globe: (0.09, 0.1, 0)
        case .ring: (0.2, -0.16, 0)
        }
    }
}

/// Carries the globe's spin on to a full turn ahead: a cubic from the current speed to rest.
private struct Coast {
    let start: Double, startSpeed: Double, distance: Double, duration: Double
    var time = 0.0

    init(from start: Double, speed: Double) {
        // With less room than this it could not stop in 0.6 s without going backwards.
        let nearest = start + speed * 0.235, fullTurn = 2 * Double.pi
        (self.start, startSpeed) = (start, speed)
        distance = (nearest / fullTurn).rounded(.up) * fullTurn - start
        duration = max(0.6, distance / 3.8)
    }

    var now: (angle: Double, speed: Double) {
        let t = min(time / duration, 1), left = 1 - t
        return (start + startSpeed * duration * t * left * left + distance * t * t * (3 - 2 * t),
                startSpeed * left * (1 - 3 * t) + distance / duration * 6 * t * left)
    }
}

private struct Spring {
    var value: Double
    private var velocity = 0.0
    private(set) var isResting = true

    init(_ value: Double = 0) { self.value = value }

    mutating func step(_ dt: Double, to target: Double, stiffness: Double, damping: Double) {
        velocity += ((target - value) * stiffness - velocity * damping) * dt
        value += velocity * dt
        isResting = abs(target - value) < 0.001 && abs(velocity) < 0.01
        if isResting { (value, velocity) = (target, 0) }
    }
}
