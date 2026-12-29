import Foundation
import Testing
@testable import NoteCalCore

struct DotSeaTests {
    private static let looks: [DotSea.Look] = [.calm, .reading, OnboardingData(activity: .moderate).sea(for: .activity), OnboardingData(goal: .lose).sea(for: .goal)]

    private static func onScreen(_ dots: [DotSea.Dot]) -> [DotSea.Dot] {
        dots.filter { abs($0.x) < 201 && abs($0.y) < 440 && $0.tone > 0.01 }
    }

    private static func run(_ sea: inout DotSea, seconds: Double, pull: Double = 0, level: Double = 0) {
        for _ in 0..<Int(seconds * 60) { sea.step(1 / 60, pull: pull, level: level) }
    }

    @Test(arguments: looks, [201.0, 330])
    func reachesPastBothSidesAndHasEnoughDots(look: DotSea.Look, halfWidth: Double) {
        var sea = DotSea(look, halfWidth: halfWidth)
        for pull in [0.0, 900, -900] {
            Self.run(&sea, seconds: 1.5, pull: pull)
            let dots = sea.dots.filter { $0.tone > 0 }
            #expect(sea.dots.count > DotShape.count)
            #expect(dots.allSatisfy { $0.x.isFinite && $0.y.isFinite && (0...1).contains($0.depth) && (0...1).contains($0.tone) })
            for height in stride(from: 0.0, to: 400, by: 50) {
                let row = dots.filter { abs($0.y - height) < 40 }
                #expect(row.contains { $0.x < -halfWidth + 5 } && row.contains { $0.x > halfWidth - 5 })
            }
        }
    }

    /// Every dot has a dot right beside it in the next frame, so nothing jumps while the ruler is dragged, stopped and flicked back.
    @Test func draggingNeverJumps() {
        var sea = DotSea(.calm), last = Self.onScreen(sea.dots)
        for frame in 0..<240 {
            let pull = frame < 90 ? 1500.0 : frame < 120 ? 0 : -2500
            sea.step(1 / 60, pull: pull)
            let next = sea.dots
            let largest = stride(from: frame % 11, to: last.count, by: 11).map { last[$0] }.map { dot in next.map { hypot($0.x - dot.x, $0.y - dot.y) }.min()! }.max()!
            #expect(largest < 7)
            last = Self.onScreen(next)
        }
    }

    @Test func waterFollowsTheFingerThenRests() {
        var pulled = DotSea(.calm), still = DotSea(.calm)
        func middle(_ sea: DotSea) -> Double { sea.dots[0].x }
        Self.run(&pulled, seconds: 0.25, pull: 600)
        Self.run(&still, seconds: 0.25)
        #expect(middle(pulled) < middle(still) - 3)
        Self.run(&pulled, seconds: 3)
        let before = middle(pulled)
        Self.run(&pulled, seconds: 0.1)
        #expect(abs(middle(pulled) - before) < 1)
    }

    @Test func activityMakesHigherWaves() {
        func range(_ level: Double) -> Double {
            var sea = DotSea(OnboardingData(activity: .moderate).sea(for: .activity), level: level)
            Self.run(&sea, seconds: 1, level: level)
            let heights = sea.dots.filter { abs($0.x) < 201 && $0.depth > 0.5 && $0.depth < 0.6 }.map(\.y)
            return heights.max()! - heights.min()!
        }
        #expect(range(4) > range(0) + 30)
    }
}
