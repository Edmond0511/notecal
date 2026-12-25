import Foundation

/// Turns the dots in 3D and projects them onto the screen.
public struct DotCamera: Sendable {
    public private(set) var isSettled = false

    private var yaw = Spring(), pitch = Spring(), lift = Spring(), evenness = Spring()
    private var turning = Spring(), drag = Spring(), spinSpeed = Spring(), sway = Spring()
    private var push = 0.0, spin = 0.0, clock = 0.0, sinceChange = 0.0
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

    /// Hand this to `DotSwarm.rotate` before leaving the globe: it has no front, so the dots can keep the spin and the next shape faces front.
    public mutating func takeSpin() -> (angle: Double, speed: Double) {
        let taken = (angle: spin, speed: spinSpeed.value)
        (spin, spinSpeed) = (0, Spring())
        aim()
        isSettled = false
        return taken
    }

    public mutating func step(_ dt: Double, kind: DotSwarm.Kind, tilt: Double, slope: Double = 0) {
        let dt = min(max(dt, 0), 0.034)
        if kind != self.kind { sinceChange = 0 }
        self.kind = kind
        clock += dt
        sinceChange += dt

        let pose = Self.pose(kind, slope: slope)
        // The sheet turns in step with its slope, which `DotFieldMotion` moves on the same spring.
        yaw.step(dt, to: pose.yaw, stiffness: kind == .sheet ? 30 : 40, damping: kind == .sheet ? 11 : 12.6)
        pitch.step(dt, to: pose.pitch, stiffness: 40, damping: 12.6)
        lift.step(dt, to: pose.lift, stiffness: 40, damping: 12.6)
        evenness.step(dt, to: pose.evenness, stiffness: 40, damping: 12.6)
        push = abs(push) < 0.001 ? 0 : push * exp(-5 * dt)
        turning.step(dt, to: push, stiffness: 38, damping: 12.3)
        drag.step(dt, to: tilt, stiffness: 60, damping: 15.5)
        // Shapes that stand still stop swaying after 5 s, so the view can stop its clock.
        let sways = kind == .wave || kind == .sheet || kind == .globe || (sinceChange < 5 && kind != .scene && kind != .balls)
        sway.step(dt, to: sways ? 1 : 0, stiffness: 5, damping: 4.6)

        spinSpeed.step(dt, to: kind == .globe ? 0.5 : 0, stiffness: 30, damping: 11)
        spin += spinSpeed.value * dt
        aim()
        isSettled = sway.value == 0 && spinSpeed.value == 0 && kind != .globe && push == 0
            && yaw.isResting && pitch.isResting && lift.isResting && evenness.isResting && turning.isResting && drag.isResting
    }

    public mutating func snap(kind: DotSwarm.Kind, slope: Double = 0) {
        let pose = Self.pose(kind, slope: slope)
        self.kind = kind
        (yaw, pitch, lift, evenness) = (Spring(pose.yaw), Spring(pose.pitch), Spring(pose.lift), Spring(pose.evenness))
        (turning, drag, spinSpeed, sway) = (Spring(), Spring(), Spring(), Spring())
        (push, spin, clock, sinceChange) = (0, 0, 0, 0)
        aim()
        isSettled = true
    }

    public func project(_ point: SIMD3<Double>) -> (x: Double, y: Double, depth: Double) {
        let x = point.x * yawAxis.x + point.z * yawAxis.y
        let turned = point.z * yawAxis.x - point.x * yawAxis.y
        let y = point.y * pitchAxis.x - turned * pitchAxis.y
        let z = point.y * pitchAxis.y + turned * pitchAxis.x
        let scale = 640 / (640 + z)
        // Digits at both ends of a turned number stay equally dark.
        let shade = z + point.x * yawAxis.y * evenness.value
        return (x * scale, y * scale, min(max((52 + lift.value - shade) / 21 / 4, 0), 1))
    }

    /// The point that a camera facing front, as for `.scene` and `.balls`, shows at this place and depth.
    static func flat(x: Double, y: Double, depth: Double) -> SIMD3<Double> {
        let z = 52 - depth * 84, scale = (640 + z) / 640
        return SIMD3(x * scale, y * scale, z)
    }

    private mutating func aim() {
        let angle = yaw.value + turning.value + drag.value + spin
            + sin(clock * 0.8) * 0.12 * sway.value
        yawAxis = SIMD2(cos(angle), sin(angle))
        pitchAxis = SIMD2(cos(pitch.value), sin(pitch.value))
    }

    private static func pose(_ kind: DotSwarm.Kind, slope: Double) -> (yaw: Double, pitch: Double, lift: Double, evenness: Double) {
        switch kind {
        case .symbol, .number: (0.13, 0.1, 6, 1)
        case .wave: (0.5, 0.6, 0, 0)
        case .sheet: (0.32 * slope, 0.5, -50, 0)
        case .globe: (0.09, 0.1, 0, 0)
        case .ring: (0.2, -0.16, 0, 0)
        case .scene, .balls: (0, 0, 0, 0)
        }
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
