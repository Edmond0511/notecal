import Foundation
import Testing
@testable import NoteCalCore

struct DotCameraTests {
    private static let corner = SIMD3(120.0, 60.0, 10.0)

    private static func run(_ camera: inout DotCamera, seconds: Double, kind: DotSwarm.Kind, tilt: Double = 0) {
        for _ in 0..<Int(seconds * 60) { camera.step(1 / 60, kind: kind, tilt: tilt) }
    }

    @Test func nearPointsHaveMoreDepth() {
        var camera = DotCamera()
        camera.snap(kind: .ring)
        let near = camera.project(SIMD3(50, 0, -30)), far = camera.project(SIMD3(50, 0, 30))
        #expect(near.depth > far.depth)
        #expect(camera.project(SIMD3(0, 0, -300)).depth == 1 && camera.project(SIMD3(0, 0, 300)).depth == 0)
        #expect(abs(camera.project(.zero).depth - 52.0 / 84) < 1e-9)
    }

    @Test(arguments: [DotSwarm.Kind.symbol, .number, .ring, .wave, .globe])
    func onlyWaveAndGlobeNeverRest(kind: DotSwarm.Kind) {
        var camera = DotCamera(), still = DotCamera()
        Self.run(&camera, seconds: 2, kind: .globe)
        camera.turn(forward: true)
        Self.run(&camera, seconds: 3, kind: kind)
        #expect(!camera.isSettled)
        Self.run(&camera, seconds: 9, kind: kind)
        still.snap(kind: kind)
        #expect(camera.isSettled == (kind != .wave && kind != .globe))
        guard camera.isSettled else { return }
        let a = camera.project(Self.corner), b = still.project(Self.corner)
        #expect(abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01)
    }

    @Test func turnsFollowTheDirection() {
        var forward = DotCamera(), back = DotCamera()
        forward.turn(forward: true)
        back.turn(forward: false)
        Self.run(&forward, seconds: 0.25, kind: .symbol)
        Self.run(&back, seconds: 0.25, kind: .symbol)
        #expect(forward.project(SIMD3(0, 0, -60)).x < back.project(SIMD3(0, 0, -60)).x - 10)
    }

    /// Points 175 from the center, all around the turning axis, stepped at 60 a second.
    private static func largestMove(_ camera: inout DotCamera, seconds: Double) -> Double {
        let points = (0..<90).map { SIMD3(cos(Double($0) * .pi / 45), 0, sin(Double($0) * .pi / 45)) * 175 }
        return (0..<Int((seconds * 60).rounded())).reduce(0) { largest, _ in
            let last = points.map(camera.project)
            camera.step(1 / 60, kind: .number, tilt: 0)
            return zip(last, points.map(camera.project)).reduce(largest) { max($0, hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y)) }
        }
    }

    @Test(arguments: [0.07, 0.4, 2], [true, false])
    func turnsNeverJump(gap: Double, forward: Bool) {
        var camera = DotCamera()
        camera.turn(forward: true)
        #expect(Self.largestMove(&camera, seconds: gap) < 12)
        camera.turn(forward: forward)
        #expect(Self.largestMove(&camera, seconds: 2) < 12)
    }

    @Test(arguments: [0.02, 0.3, 0.7, 1.15, 1.6, 2, 2.2, 2.4, 3, 5])
    func leavingTheGlobeNeverJumps(dwell: Double) {
        var camera = DotCamera()
        Self.run(&camera, seconds: dwell, kind: .globe)
        #expect(Self.largestMove(&camera, seconds: 3) < 25)
    }

    @Test func tiltTurnsTheShapeAndLetsGo() {
        var camera = DotCamera()
        Self.run(&camera, seconds: 12, kind: .number)
        let rest = camera.project(Self.corner)
        Self.run(&camera, seconds: 1, kind: .number, tilt: 0.5)
        #expect(camera.project(Self.corner).x < rest.x - 2)
        Self.run(&camera, seconds: 3, kind: .number)
        #expect(camera.isSettled && abs(camera.project(Self.corner).x - rest.x) < 0.01)
    }
}
