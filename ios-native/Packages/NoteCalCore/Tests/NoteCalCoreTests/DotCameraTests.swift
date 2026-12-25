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
        #expect(camera.project(SIMD3(50, 0, -30)).depth > camera.project(SIMD3(50, 0, 30)).depth)
        #expect(camera.project(SIMD3(0, 0, -300)).depth == 1 && camera.project(SIMD3(0, 0, 300)).depth == 0)
        #expect(abs(camera.project(.zero).depth - 52.0 / 84) < 1e-9)
    }

    @Test(arguments: [DotSwarm.Kind.symbol, .number, .ring, .wave, .sheet, .globe])
    func onlyTheWaveSheetAndGlobeKeepMoving(kind: DotSwarm.Kind) {
        var camera = DotCamera(), still = DotCamera()
        Self.run(&camera, seconds: 2, kind: .globe)
        _ = camera.takeSpin()
        camera.turn(forward: true)
        Self.run(&camera, seconds: 3, kind: kind)
        #expect(!camera.isSettled)
        Self.run(&camera, seconds: 9, kind: kind)
        still.snap(kind: kind)
        #expect(camera.isSettled == (kind != .wave && kind != .sheet && kind != .globe))
        #expect(!camera.isSettled || Self.move([Self.corner], camera, [Self.corner], still) < 0.01)
    }

    @Test func bothEndsOfANumberAreEquallyDark() {
        var number = DotCamera(), ring = DotCamera()
        Self.run(&number, seconds: 12, kind: .number, tilt: 0.3)
        Self.run(&ring, seconds: 12, kind: .ring, tilt: 0.3)
        let left = SIMD3(-150.0, 0, 0), right = SIMD3(150.0, 0, 0)
        #expect(abs(number.project(left).depth - number.project(right).depth) < 0.01)
        #expect(abs(ring.project(left).depth - ring.project(right).depth) > 0.5)
    }

    @Test(arguments: [true, false])
    func turnsFollowTheDirection(forward: Bool) {
        var camera = DotCamera()
        camera.turn(forward: forward)
        Self.run(&camera, seconds: 0.25, kind: .symbol)
        #expect((camera.project(SIMD3(0, 0, -60)).x < 0) == forward)
    }

    private static func move(_ a: [SIMD3<Double>], _ from: DotCamera, _ b: [SIMD3<Double>], _ to: DotCamera) -> Double {
        zip(a.map(from.project), b.map(to.project)).map { hypot($1.x - $0.x, $1.y - $0.y) }.max() ?? 0
    }

    /// Points 175 from the center, all around the turning axis, stepped at 60 a second.
    private static func largestMove(_ camera: inout DotCamera, seconds: Double) -> Double {
        let points = (0..<90).map { SIMD3(cos(Double($0) * .pi / 45), 0, sin(Double($0) * .pi / 45)) * 175 }
        return (0..<Int((seconds * 60).rounded())).reduce(0) { largest, _ in
            let last = camera
            camera.step(1 / 60, kind: .number, tilt: 0)
            return max(largest, move(points, last, points, camera))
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

    @Test(arguments: [0.02, 0.3, 0.7, 1.15, 1.6, 2, 3, 5])
    func numbersFaceFrontAfterTheGlobe(dwell: Double) {
        var camera = DotCamera(), swarm = DotSwarm(points: DotSwarmTests.globe, kind: .globe)
        Self.run(&camera, seconds: dwell, kind: .globe)
        var last = (swarm.positions, camera)
        let spin = camera.takeSpin()
        swarm.rotate(by: spin.angle, speed: spin.speed)
        #expect(Self.move(last.0, last.1, swarm.positions, camera) < 1e-9)
        swarm.move(to: DotSwarmTests.before, kind: .number)
        for _ in 0..<600 {
            swarm.step(1 / 60)
            camera.step(1 / 60, kind: .number, tilt: 0)
            #expect(Self.move(last.0, last.1, swarm.positions, camera) < 25)
            last = (swarm.positions, camera)
        }
        let front = swarm.targetIndex.map { DotSwarmTests.before[$0] }
        #expect(Self.move(swarm.positions, camera, front, camera) < 0.5)
        #expect(abs(camera.project(SIMD3(0, 0, 100)).x) < 100 * sin(0.22))
    }

    @Test func theSheetTurnsWithItsSlope() {
        var camera = DotCamera(), last = 0.0
        camera.snap(kind: .sheet, slope: 1)
        let near = SIMD3(0.0, 0, -100)
        last = camera.project(near).x
        #expect(last < -30)
        for goal in [-1.0, 1, 0, -1] {
            for _ in 0..<12 {
                camera.step(1 / 60, kind: .sheet, tilt: 0, slope: goal)
                let x = camera.project(near).x
                #expect(abs(x - last) < 4)
                last = x
            }
        }
        for _ in 0..<120 { camera.step(1 / 60, kind: .sheet, tilt: 0, slope: -1) }
        #expect(camera.project(near).x > 15)
    }

    @Test func tiltTurnsTheShapeAndLetsGo() {
        var camera = DotCamera()
        Self.run(&camera, seconds: 12, kind: .ring)
        let rest = camera.project(Self.corner)
        Self.run(&camera, seconds: 1, kind: .ring, tilt: 0.5)
        #expect(camera.project(Self.corner).x < rest.x - 2)
        Self.run(&camera, seconds: 3, kind: .ring)
        #expect(camera.isSettled && abs(camera.project(Self.corner).x - rest.x) < 0.01)
    }
}
