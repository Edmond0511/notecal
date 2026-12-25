import Foundation
import Testing
@testable import NoteCalCore

struct DotShapeTests {
    @Test(arguments: [
        .sex(.female), .sex(.male), .sex(.other), .number("28"), .number(""), .wave(amplitude: 58), .sheet(slope: -1), .globe,
        .ring(protein: 0.3, fat: 0.3, carbs: 0.4), .ring(protein: 1, fat: 0, carbs: 0),
    ] as [DotShape])
    func everyShapeHasAllDots(shape: DotShape) {
        let layout = shape.layout(phase: 2)
        #expect(layout.points.count == DotShape.count)
        #expect(layout.points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }

    @Test(arguments: ["1", "28", "46", "173", "1111", "9999", "5'10\"", "8'0\""])
    func numbersFitTheScreen(text: String) throws {
        let layout = DotShape.number(text).layout()
        let height = try #require(layout.digitHeight)
        #expect(layout.points.count == DotShape.count)
        #expect(layout.points.allSatisfy { abs($0.x) <= 175 && abs($0.y) <= height / 2 + 5 })
        #expect(Set(try #require(layout.keys)).count == text.count)
    }

    @Test func numbersShareTheKeysOfEqualDigitsInTheSamePlace() throws {
        let from = Set(try #require(DotShape.number("28").layout().keys))
        #expect(from.intersection(try #require(DotShape.number("29").layout().keys)).count == 1)
        #expect(from.isDisjoint(with: try #require(DotShape.number("82").layout().keys)))
    }

    @Test(arguments: [.number("28"), .sex(.male)] as [DotShape])
    func numbersAndSymbolsAreDeepAndStill(shape: DotShape) {
        let points = shape.layout().points
        #expect(points.map(\.z).max()! - points.map(\.z).min()! > 40)
        #expect(shape.layout(phase: 2) == shape.layout())
    }

    @Test(arguments: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"])
    func everyDigitHasRoomForItsDots(digit: String) throws {
        for text in ["DD", "DDD", "DDDD", "D'D\"", "D'1D\""] {
            let layout = DotShape.number(text.replacing("D", with: digit)).layout(), keys = try #require(layout.keys)
            let first = zip(keys, layout.points).filter { $0.0 == keys[0] }.map(\.1)
            #expect(Set(first).count < first.count)
        }
    }

    @Test(arguments: ["2", "4", "5", "7"])
    func cornersHaveNoNotchAndNoPile(digit: Character) throws {
        let tubes = try #require(DotTubes.digits[digit]), spacing = 0.06
        let dots = tubes.dots(around: 10, spacing: spacing)
        for (index, dot) in dots.enumerated() {
            let gaps = dots.indices.filter { $0 != index }.map { other in
                let way = dots[other] - dot
                return (way * way).sum().squareRoot()
            }
            #expect(gaps.min()! > spacing * 0.7 && gaps.min()! < spacing * 1.6)
        }
    }

    @Test func emptyNumberIsTheGlobe() {
        #expect(DotShape.number("").layout() == DotShape.globe.layout())
    }

    @Test(arguments: [DotShape.wave(amplitude: 9), .sheet(slope: 0)])
    func phaseMovesTheShape(shape: DotShape) {
        #expect(shape.layout(phase: 0) != shape.layout(phase: 1))
    }

    private static func sheet(_ slope: Double, phase: Double) -> [(x: Double, y: Double, depth: Double)] {
        var camera = DotCamera()
        camera.snap(kind: .sheet, slope: slope)
        return DotShape.sheet(slope: slope).layout(phase: phase).points.map(camera.project)
    }

    private static let phases = (0..<48).map { Double($0) * .pi / 8 }

    @Test(arguments: [1.0, 0, -1])
    func sheetSlopesOnScreen(slope: Double) {
        for phase in Self.phases {
            let points = Self.sheet(slope, phase: phase)
            let left = points.filter { (-201 ... -150).contains($0.x) }.map(\.y), right = points.filter { (150...201).contains($0.x) }.map(\.y)
            let drop = right.reduce(0, +) / Double(right.count) - left.reduce(0, +) / Double(left.count)
            #expect(abs(drop - slope * 240) < 40)
        }
    }

    @Test(arguments: [1.0, 0, -1])
    func sheetRunsOffTheSidesAndStaysBetweenTitleAndChoices(slope: Double) {
        for phase in Self.phases {
            let points = Self.sheet(slope, phase: phase)
            for row in stride(from: 0, to: DotShape.count, by: 36) {
                #expect(points[row].x < -205 && points[row + 35].x > 205)
            }
            #expect(points.filter { abs($0.x) < 205 }.allSatisfy { abs($0.y) < 255 })
        }
    }

    @Test func loseAndGainMirrorEachOther() {
        func calm(_ slope: Double) -> [(x: Double, y: Double, depth: Double)] {
            var camera = DotCamera()
            camera.snap(kind: .sheet, slope: slope)
            // Ripples cancel out over whole turns.
            let moments = (0..<16).map { DotShape.sheet(slope: slope).layout(phase: Double($0) * 5 * .pi / 16).points }
            return moments[0].indices.map { dot in camera.project(moments.reduce(.zero) { $0 + $1[dot] } / 16) }
        }
        let lose = calm(1), gain = calm(-1)
        for dot in lose.indices {
            let twin = gain[dot / 36 * 36 + 35 - dot % 36]
            #expect(abs(lose[dot].x + twin.x) < 0.01 && abs(lose[dot].y - twin.y) < 0.01)
        }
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
