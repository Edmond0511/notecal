import Foundation
import Testing
@testable import NoteCalCore

struct DotShapeTests {
    @Test(arguments: [
        .sex(.female), .sex(.male), .sex(.other), .number("28"), .number(""), .wave(amplitude: 58, slope: -1), .globe,
        .ring(protein: 0.3, fat: 0.3, carbs: 0.4), .ring(protein: 1, fat: 0, carbs: 0),
    ] as [DotShape])
    func everyShapeHasAllDots(shape: DotShape) {
        let layout = shape.layout(phase: 2)
        #expect(layout.points.count == DotShape.count)
        #expect(layout.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }

    @Test(arguments: ["1", "28", "173", "1111", "9999", "5'10\"", "8'0\""])
    func numbersFitTheScreen(text: String) throws {
        let layout = DotShape.number(text).layout()
        let height = try #require(layout.digitHeight)
        #expect(layout.points.count == DotShape.count)
        #expect(layout.points.allSatisfy { abs($0.x) <= 175 && abs($0.y) <= height / 2 + 5 })
        #expect(Set(try #require(layout.keys)).count == DotShape.count)
    }

    @Test func numbersShareTheKeysOfEqualDigitsInTheSamePlace() throws {
        let from = Set(try #require(DotShape.number("28").layout().keys))
        let shared = from.intersection(try #require(DotShape.number("29").layout().keys))
        #expect(shared.count == 370)
        #expect(from.isDisjoint(with: try #require(DotShape.number("82").layout().keys)))
    }

    @Test(arguments: [.number("28"), .sex(.male)] as [DotShape])
    func numbersAndSymbolsAreDeepAndMove(shape: DotShape) {
        let points = shape.layout(phase: 0).points, later = shape.layout(phase: 0.02).points
        #expect(points.map(\.z).max()! - points.map(\.z).min()! > 40)
        #expect(points != later)
        #expect(zip(points, later).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 1 && abs($0.z - $1.z) < 1 })
    }

    @Test func emptyNumberIsTheGlobe() {
        #expect(DotShape.number("").layout() == DotShape.globe.layout())
    }

    @Test func positiveSlopeFallsAndPhaseMovesTheWave() {
        let falling = DotShape.wave(amplitude: 0, slope: 1).layout().points
        #expect(falling[29].y > falling[0].y)
        let wave = DotShape.wave(amplitude: 9, slope: 0)
        #expect(wave.layout(phase: 0) != wave.layout(phase: 1))
    }

    @Test func ringSegmentsFollowTheShares() throws {
        let layout = DotShape.ring(protein: 600, fat: 900, carbs: 1500).layout()
        let segments = try #require(layout.segments)
        #expect(layout == DotShape.ring(protein: 0.2, fat: 0.3, carbs: 0.5).layout())
        for (segment, share) in [0.2, 0.3, 0.5].enumerated() {
            let dots = segments.filter { $0 == segment }.count
            #expect(abs(Double(dots) - share * 900) <= 12)
        }
    }

    @Test func ringLeavesGapsBetweenSegments() throws {
        let layout = DotShape.ring(protein: 0.2, fat: 0.3, carbs: 0.5).layout()
        let segments = try #require(layout.segments)
        let angles = layout.points.map { point in
            let angle = atan2(point.y, point.x) + .pi / 2
            return angle < 0 ? angle + 2 * .pi : angle
        }
        let ranges = (0..<3).map { segment in
            let own = zip(angles, segments).filter { $0.1 == segment }.map(\.0)
            return (start: own.min()!, end: own.max()!)
        }
        #expect(ranges[1].start - ranges[0].end >= 0.075)
        #expect(ranges[2].start - ranges[1].end >= 0.075)
        #expect(ranges[0].start + 2 * .pi - ranges[2].end >= 0.075)
    }

    @Test func ringLiesOnTheTorus() {
        for point in DotShape.ring(protein: 0.3, fat: 0.3, carbs: 0.4).layout().points {
            let fromCenterLine = hypot(hypot(point.x, point.y) - 142, point.z)
            #expect(abs(fromCenterLine - 23) < 1e-9)
        }
    }
}
