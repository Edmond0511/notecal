import Foundation
import Testing
@testable import NoteCalCore

struct DotShapeTests {
    @Test(arguments: [.ring(protein: 0.3, fat: 0.3, carbs: 0.4), .ring(protein: 1, fat: 0, carbs: 0), .balls(count: 13, slope: 1)] as [DotShape])
    func everyShapeHasAllDots(shape: DotShape) {
        let points = shape.layout().points
        #expect(points.count == DotShape.count)
        #expect(points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        let seen = points.map(DotCamera(kind: shape.kind).project)
        #expect(seen.allSatisfy { abs($0.x) <= DotShape.area.width / 2 && abs($0.y) <= DotShape.area.height / 2 })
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
            let fromCenterLine = hypot(hypot(point.x, point.y) - DotShape.ringRadius, point.z)
            #expect(abs(fromCenterLine - DotShape.tubeRadius) < 1e-9)
        }
    }
}
