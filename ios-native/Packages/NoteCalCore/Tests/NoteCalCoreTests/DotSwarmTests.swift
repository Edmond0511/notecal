import Foundation
import Testing
@testable import NoteCalCore

struct DotSwarmTests {
    private static let ring = DotShape.ring(protein: 0.3, fat: 0.3, carbs: 0.4).layout().points
    private static let balls = DotShape.balls(count: 13, slope: 1).layout().points
    private static let sea = DotSea(.calm).dots.prefix(DotShape.count).map { DotCamera.flat(x: $0.x, y: $0.y, depth: $0.depth) }

    private static func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }

    private static func largestGap(_ swarm: DotSwarm, _ points: [SIMD3<Double>]) -> Double {
        points.indices.map { distance(swarm.positions[$0], points[swarm.targetIndex[$0]]) }.max() ?? 0
    }

    @Test(arguments: [60, 120])
    func everyShapeIsReachedSmoothly(rate: Int) {
        var swarm = DotSwarm(points: Self.sea, kind: .sea)
        for (points, kind) in [(Self.ring, DotSwarm.Kind.ring), (Self.balls, .balls), (Self.ring, .ring), (Self.sea, .sea)] {
            swarm.move(to: points, kind: kind)
            #expect(swarm.targetIndex.sorted() == Array(points.indices) && !swarm.isSettled)
            for _ in 0..<(2 * rate) {
                let last = swarm.positions
                swarm.step(1 / Double(rate))
                #expect(zip(last, swarm.positions).allSatisfy { Self.distance($0, $1) < 70 })
            }
            #expect(Self.largestGap(swarm, points) < 0.5 && swarm.isSettled)
        }
    }

    @Test func interruptingAMoveDoesNotJump() {
        var swarm = DotSwarm(points: Self.sea, kind: .sea)
        swarm.move(to: Self.ring, kind: .ring)
        for _ in 0..<20 { swarm.step(1 / 60) }
        let halfway = swarm.positions
        swarm.move(to: Self.balls, kind: .balls)
        swarm.step(1 / 60)
        #expect(zip(halfway, swarm.positions).allSatisfy { Self.distance($0, $1) < 40 })
    }

    @Test func movingWaterKeepsTheMatch() {
        var swarm = DotSwarm(points: Self.ring, kind: .ring)
        swarm.move(to: Self.sea, kind: .sea)
        let match = swarm.targetIndex
        swarm.update(points: Self.sea.map { $0 + SIMD3(0, 12, 0) })
        #expect(swarm.targetIndex == match && !swarm.isSettled)
    }
}
