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
        #expect(camera.project(SIMD3(0, 0, -300)).depth == 1)
        #expect(camera.project(SIMD3(0, 0, 300)).depth == 0)
        #expect(abs(camera.project(.zero).depth - 52.0 / 84) < 1e-9)
    }

    @Test(arguments: [DotSwarm.Kind.symbol, .number, .ring])
    func comesToRestInTheSnappedPose(kind: DotSwarm.Kind) {
        var camera = DotCamera(), still = DotCamera()
        Self.run(&camera, seconds: 2, kind: .globe)
        camera.turn(forward: true)
        Self.run(&camera, seconds: 3, kind: kind)
        #expect(!camera.isSettled)
        Self.run(&camera, seconds: 9, kind: kind)
        still.snap(kind: kind)
        #expect(camera.isSettled && still.isSettled)
        let a = camera.project(Self.corner), b = still.project(Self.corner)
        #expect(abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01)
    }

    @Test(arguments: [DotSwarm.Kind.wave, .globe])
    func livingShapesNeverRest(kind: DotSwarm.Kind) {
        var camera = DotCamera()
        Self.run(&camera, seconds: 20, kind: kind)
        #expect(!camera.isSettled)
    }

    @Test func turnsFollowTheDirection() {
        let front = SIMD3(0.0, 0.0, -60.0)
        var forward = DotCamera(), back = DotCamera()
        forward.turn(forward: true)
        back.turn(forward: false)
        Self.run(&forward, seconds: 0.1, kind: .symbol)
        Self.run(&back, seconds: 0.1, kind: .symbol)
        #expect(forward.project(front).x < back.project(front).x - 10)
    }

    @Test func tiltTurnsTheShapeAndLetsGo() {
        var camera = DotCamera()
        Self.run(&camera, seconds: 12, kind: .number)
        let rest = camera.project(Self.corner)
        Self.run(&camera, seconds: 1, kind: .number, tilt: 0.5)
        #expect(camera.project(Self.corner).x < rest.x - 2)
        Self.run(&camera, seconds: 3, kind: .number)
        #expect(camera.isSettled)
        #expect(abs(camera.project(Self.corner).x - rest.x) < 0.01)
    }
}
