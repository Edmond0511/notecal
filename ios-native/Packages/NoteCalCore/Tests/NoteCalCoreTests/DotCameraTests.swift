import Foundation
import Testing
@testable import NoteCalCore

struct DotCameraTests {
    private static let corner = SIMD3(120.0, 60.0, 10.0)

    private static func run(_ camera: inout DotCamera, seconds: Double, kind: DotSwarm.Kind) {
        for _ in 0..<Int(seconds * 60) { camera.step(1 / 60, kind: kind) }
    }

    @Test func nearPointsHaveMoreDepth() {
        let camera = DotCamera(kind: .ring)
        #expect(camera.project(SIMD3(50, 0, -30)).depth > camera.project(SIMD3(50, 0, 30)).depth)
        #expect(camera.project(SIMD3(0, 0, -300)).depth == 1 && camera.project(SIMD3(0, 0, 300)).depth == 0)
    }

    @Test(arguments: [DotSwarm.Kind.sea, .balls])
    func flatShapesKeepPlaceAndDepth(kind: DotSwarm.Kind) {
        let seen = DotCamera(kind: kind).project(DotCamera.flat(x: 90, y: -40, depth: 0.7))
        #expect(abs(seen.x - 90) < 1e-9 && abs(seen.y + 40) < 1e-9 && abs(seen.depth - 0.7) < 1e-9)
    }

    @Test(arguments: [DotSwarm.Kind.ring, .balls])
    func comesToRest(kind: DotSwarm.Kind) {
        var camera = DotCamera(kind: .sea)
        camera.turn(forward: true)
        Self.run(&camera, seconds: 3, kind: kind)
        #expect(!camera.isSettled)
        Self.run(&camera, seconds: 9, kind: kind)
        let a = camera.project(Self.corner), b = DotCamera(kind: kind).project(Self.corner)
        #expect(camera.isSettled && hypot(a.x - b.x, a.y - b.y) < 0.01)
    }

    @Test(arguments: [true, false])
    func turnsFollowTheDirection(forward: Bool) {
        var camera = DotCamera(kind: .sea)
        camera.turn(forward: forward)
        Self.run(&camera, seconds: 0.25, kind: .sea)
        #expect((camera.project(SIMD3(0, 0, -60)).x < 0) == forward)
    }

    @Test(arguments: [0.07, 0.4, 2], [true, false])
    func turnsNeverJump(gap: Double, forward: Bool) {
        let points = (0..<90).map { SIMD3(cos(Double($0) * .pi / 45), 0, sin(Double($0) * .pi / 45)) * 175 }
        var camera = DotCamera(kind: .sea)
        for (way, seconds) in [(true, gap), (forward, 2)] {
            camera.turn(forward: way)
            for _ in 0..<Int((seconds * 60).rounded()) {
                let last = points.map(camera.project)
                camera.step(1 / 60, kind: .ring)
                #expect(zip(last, points.map(camera.project)).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 12 })
            }
        }
    }
}
