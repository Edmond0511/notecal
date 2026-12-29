import Foundation

/// Turns the dots in 3D and projects them onto the screen.
public struct DotCamera: Sendable {
    public private(set) var isSettled = false

    private var yaw = Spring(), pitch = Spring(), turning = Spring(), sway = Spring()
    private var push = 0.0, clock = 0.0, sinceChange = 0.0
    private var kind = DotSwarm.Kind.sea
    private var yawAxis = SIMD2(1.0, 0.0), pitchAxis = SIMD2(1.0, 0.0)

    public init(kind: DotSwarm.Kind) {
        let pose = Self.pose(kind)
        (self.kind, yaw, pitch) = (kind, Spring(pose.yaw), Spring(pose.pitch))
        aim()
    }

    public mutating func turn(forward: Bool) {
        // The angle follows this fading push, so it leaves from rest and peaks near 0.38 rad.
        push = forward ? 1.28 : -1.28
        sinceChange = 0
        isSettled = false
    }

    public mutating func step(_ dt: Double, kind: DotSwarm.Kind) {
        let dt = min(max(dt, 0), 0.034)
        if kind != self.kind { sinceChange = 0 }
        self.kind = kind
        clock += dt
        sinceChange += dt

        let pose = Self.pose(kind)
        yaw.step(dt, to: pose.yaw, stiffness: 40, damping: 12.6)
        pitch.step(dt, to: pose.pitch, stiffness: 40, damping: 12.6)
        push = abs(push) < 0.001 ? 0 : push * exp(-5 * dt)
        turning.step(dt, to: push, stiffness: 38, damping: 12.3)
        // The ring stops swaying after 5 s, so the view can stop its clock.
        sway.step(dt, to: kind == .ring && sinceChange < 5 ? 1 : 0, stiffness: 5, damping: 4.6)
        aim()
        isSettled = sway.value == 0 && sinceChange > 5 && push == 0 && yaw.isResting && pitch.isResting && turning.isResting
    }

    public func project(_ point: SIMD3<Double>) -> (x: Double, y: Double, depth: Double) {
        let x = point.x * yawAxis.x + point.z * yawAxis.y
        let turned = point.z * yawAxis.x - point.x * yawAxis.y
        let y = point.y * pitchAxis.x - turned * pitchAxis.y
        let z = point.y * pitchAxis.y + turned * pitchAxis.x
        let scale = 640 / (640 + z)
        return (x * scale, y * scale, min(max((52 - z) / 21 / 4, 0), 1))
    }

    /// The point that a camera facing front, as for `.sea` and `.balls`, shows at this place and depth.
    public static func flat(x: Double, y: Double, depth: Double) -> SIMD3<Double> {
        let z = 52 - depth * 84, scale = (640 + z) / 640
        return SIMD3(x * scale, y * scale, z)
    }

    private mutating func aim() {
        let angle = yaw.value + turning.value + sin(clock * 0.8) * 0.12 * sway.value
        yawAxis = SIMD2(cos(angle), sin(angle))
        pitchAxis = SIMD2(cos(pitch.value), sin(pitch.value))
    }

    private static func pose(_ kind: DotSwarm.Kind) -> (yaw: Double, pitch: Double) {
        kind == .ring ? (0.2, -0.16) : (0, 0)
    }
}
