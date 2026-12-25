import Foundation
import Testing
@testable import NoteCalCore

struct DotSwarmTests {
    private static let count = 300

    private static func block(x: Double, width: Double, dots: Int) -> [SIMD3<Double>] {
        (0..<dots).map { SIMD3(x + Double($0 * 7 % 20) / 20 * width, Double($0 / 20) * 160 / Double(dots / 20) - 80, Double($0 * 37 % 26) - 13) }
    }

    /// Three 100 dot blocks stand in for digits: the first two stay, the last one changes.
    static let before = block(x: -165, width: 90, dots: 100) + block(x: -45, width: 90, dots: 100) + block(x: 75, width: 90, dots: 100)
    private static let after = block(x: -165, width: 90, dots: 100) + block(x: -45, width: 90, dots: 100) + block(x: 100, width: 40, dots: 100)
    private static let keysBefore = (0..<count).map { $0 / 100 }
    private static let keysAfter = (0..<count).map { $0 < 200 ? $0 / 100 : 9 }

    static let globe = (0..<count).map { index -> SIMD3<Double> in
        let y = 1 - 2 * (Double(index) + 0.5) / Double(count), radius = (1 - y * y).squareRoot(), angle = Double(index) * 2.39996
        return SIMD3(cos(angle) * radius, y, sin(angle) * radius) * 142
    }
    private static let ring = (0..<count).map { index -> SIMD3<Double> in
        let angle = Double(index / 12) / 25 * 2 * .pi, tube = Double(index % 12) / 12 * 2 * .pi, radius = 142 + cos(tube) * 23
        return SIMD3(cos(angle) * radius, sin(angle) * radius, sin(tube) * 23)
    }
    private static let wave = (0..<count).map { SIMD3(-190 + Double($0 % 30) * 13.1, 0, -170 + Double($0 / 30) * 35) }

    private static let shapes: [(points: [SIMD3<Double>], keys: [Int]?, kind: DotSwarm.Kind)] = [
        (globe, nil, .globe), (before, nil, .symbol), (after.reversed(), nil, .symbol), (before, keysBefore, .number),
        (after, keysAfter, .number), (wave, nil, .wave), (before, keysBefore, .number), (ring, nil, .ring),
    ]

    private static func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }

    private static func largestGap(_ swarm: DotSwarm, _ points: [SIMD3<Double>]) -> Double {
        points.indices.map { distance(swarm.positions[$0], points[swarm.targetIndex[$0]]) }.max() ?? 0
    }

    @Test(arguments: [60, 120])
    func everyShapeIsReachedSmoothly(rate: Int) {
        var swarm = DotSwarm(points: Self.ring, kind: .ring)
        for shape in Self.shapes {
            swarm.move(to: shape.points, keys: shape.keys, kind: shape.kind)
            #expect(swarm.targetIndex.sorted() == Array(0..<Self.count) && !swarm.isSettled)
            var largestStep = 0.0
            for _ in 0..<(2 * rate) {
                let last = swarm.positions
                swarm.step(1 / Double(rate))
                largestStep = max(largestStep, zip(last, swarm.positions).map(Self.distance).max() ?? 0)
            }
            #expect(largestStep < 40)
            #expect(Self.largestGap(swarm, shape.points) < 0.5 && swarm.isSettled)
        }
    }

    @Test(arguments: [false, true])
    func sharedKeysStayPut(staggered: Bool) {
        var swarm = DotSwarm(points: Self.before, keys: Self.keysBefore, kind: .number)
        swarm.move(to: Self.after, keys: Self.keysAfter, kind: .number, staggered: staggered)
        #expect(Array(swarm.targetIndex[..<200]) == Array(0..<200))
        for frame in 0..<30 {
            swarm.step(1 / 60)
            if frame == 9 { #expect((Self.largestGap(swarm, Self.after) > 20) == staggered) }
            #expect((0..<200).allSatisfy { Self.distance(swarm.positions[$0], Self.before[$0]) < 0.01 })
        }
    }

    @Test(arguments: [("28", "29"), ("20", "21"), ("173", "174"), ("170", "171"), ("5'10\"", "5'11\"")])
    func unchangedDigitsKeepTheirDots(from: String, to: String) throws {
        let old = DotShape.number(from).layout(), new = DotShape.number(to).layout()
        let oldKeys = try #require(old.keys), newKeys = try #require(new.keys)
        var swarm = DotSwarm(points: old.points, keys: oldKeys, kind: .number)
        swarm.move(to: new.points, keys: newKeys, kind: .number)
        #expect(swarm.targetIndex.sorted() == Array(0..<DotShape.count))
        let shifts = old.points.indices.filter { oldKeys[$0] == oldKeys[0] && newKeys[swarm.targetIndex[$0]] == oldKeys[0] }
            .map { hypot(old.points[$0].x - new.points[swarm.targetIndex[$0]].x, old.points[$0].y - new.points[swarm.targetIndex[$0]].y) }
        #expect(shifts.sorted()[shifts.count / 2] < 3 && shifts.max()! < 20)
    }

    @Test func numbersTakeShortPaths() {
        var swarm = DotSwarm(points: Self.before, keys: Self.keysBefore, kind: .number)
        let target = Array(Self.after.reversed())
        swarm.move(to: target, keys: Array(5000..<5300), kind: .number)
        let matched = swarm.targetIndex.indices.map { Self.distance(Self.before[$0], target[swarm.targetIndex[$0]]) }.reduce(0, +)
        let scattered = swarm.targetIndex.indices.map { Self.distance(Self.before[$0], target[$0 * 7 % 300 * 11 % 300]) }.reduce(0, +)
        #expect(matched < scattered / 3)
    }

    @Test func interruptingAMoveDoesNotJump() {
        var swarm = DotSwarm(points: Self.globe, kind: .globe)
        swarm.move(to: Self.before, keys: Self.keysBefore, kind: .number)
        for _ in 0..<20 { swarm.step(1 / 60) }
        let halfway = swarm.positions
        swarm.move(to: Self.ring, kind: .ring)
        swarm.step(1 / 60)
        #expect(zip(halfway, swarm.positions).allSatisfy { Self.distance($0, $1) < 40 })
    }

    @Test func updateKeepsTheMatchAndSnapArrives() {
        var swarm = DotSwarm(points: Self.before, kind: .symbol)
        swarm.move(to: Self.wave, kind: .wave)
        let match = swarm.targetIndex, raised = Self.wave.map { $0 + SIMD3(0, 12, 0) }
        swarm.update(points: raised)
        #expect(swarm.targetIndex == match && !swarm.isSettled)
        swarm.snap()
        #expect(Self.largestGap(swarm, raised) == 0 && swarm.isSettled)
    }
}
