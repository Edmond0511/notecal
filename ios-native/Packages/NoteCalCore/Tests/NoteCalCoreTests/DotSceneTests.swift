import Foundation
import Testing
@testable import NoteCalCore

struct DotSceneTests {
    typealias Screen = (width: Double, height: Double, words: Double)

    static let pictures: [DotShape] = [.moon, .wave(amplitude: 6), .wave(amplitude: 36), .wave(amplitude: 66), .sheet(slope: 1), .sheet(slope: 0), .sheet(slope: -1)]
    /// iPhone 17 Pro, iPhone SE with normal and the largest text, iPad upright and on its side, a sheet on iPad.
    static let screens: [Screen] = [(402, 772, 71), (375, 617, 71), (375, 617, 270), (834, 1120, 71), (1210, 760, 71), (580, 560, 71)]

    /// Dots as `DotField` draws them, in points from the top of its frame.
    private static func drawn(_ scene: DotScene, on stage: DotStage) -> [(x: Double, y: Double)] {
        var camera = DotCamera()
        camera.snap(kind: .scene)
        return scene.layout.points.map { point in
            let dot = camera.project(point)
            return (dot.x * stage.unit, stage.height / 2 + dot.y * stage.unit)
        }
    }

    private static func play(_ shape: DotShape, on stage: DotStage, seconds: Double, check: ([(x: Double, y: Double)]) -> Void) {
        var scene = DotScene(shape, stage: stage)
        for frame in 0..<Int(seconds * 30) {
            scene.step(1 / 30)
            if frame.isMultiple(of: 6) { check(drawn(scene, on: stage)) }
        }
    }

    @Test(arguments: pictures)
    func wordsStayFree(picture: DotShape) {
        for screen in Self.screens {
            let stage = DotStage(width: screen.width, height: screen.height, wordsHeight: screen.words)
            for number in ["987", "1477", "2289"] {
                Self.play(.page(number: number, picture: picture), on: stage, seconds: 3) { dots in
                    #expect(dots.prefix(DotScene.numberCount).allSatisfy { $0.y > DotStage.top && $0.y < stage.wordsTop - 4 })
                    let shown = dots.dropFirst(DotScene.numberCount).filter { abs($0.x) < stage.width / 2 }
                    #expect(shown.allSatisfy { $0.y > stage.wordsTop + screen.words + 4 && $0.y < stage.height + 4 })
                }
            }
        }
    }

    @Test func waterCoversThePageBelowTheWords() {
        for screen in Self.screens {
            let stage = DotStage(width: screen.width, height: screen.height, wordsHeight: 41, isReading: true)
            Self.play(.reading, on: stage, seconds: 3) { dots in
                #expect(dots.count == DotShape.count && dots.allSatisfy { $0.y > stage.wordsTop + 41 + 10 })
                #expect(dots.map(\.x).min()! < -stage.width / 2 && dots.map(\.x).max()! > stage.width / 2 && dots.map(\.y).max()! > stage.height - 20)
            }
        }
    }

    @Test func thePictureShrinksBeforeTheNumber() {
        let roomy = DotStage(width: 375, height: 617, wordsHeight: 71), tight = DotStage(width: 375, height: 617, wordsHeight: 270)
        #expect(tight.numberScale == roomy.numberScale)
        #expect(tight.height - tight.pictureTop < roomy.height - roomy.pictureTop)
        #expect(DotStage(width: 375, height: 617, wordsHeight: 400).numberScale < roomy.numberScale)
    }

    @Test func dotsMoveSmoothlyFromPageToPage() {
        let stage = DotStage(), pages: [DotShape] = [.page(number: "1477", picture: .moon), .page(number: "2289", picture: .wave(amplitude: 36)), .page(number: "1866", picture: .sheet(slope: 1))]
        var scene = DotScene(.reading, stage: DotStage(isReading: true))
        var swarm = DotSwarm(points: scene.layout.points, kind: .scene)
        for (index, page) in pages.enumerated() {
            let before = swarm.targetIndex
            scene.show(page, stage: stage)
            let layout = scene.layout
            swarm.move(to: layout.points, keys: layout.keys, kind: .scene, split: layout.split)
            #expect(swarm.targetIndex.sorted() == Array(0..<DotShape.count))
            if index > 0 {
                #expect(zip(before, swarm.targetIndex).allSatisfy { ($0 < DotScene.numberCount) == ($1 < DotScene.numberCount) })
            }
            if index == 2 { #expect(zip(before, swarm.targetIndex).allSatisfy { $0 < DotScene.numberCount || $0 == $1 }) }
            var trail: [SIMD3<Double>] = []
            for frame in 0..<150 {
                let last = swarm.positions
                if frame == 135 { trail = scene.layout.points }
                scene.step(1 / 60)
                swarm.update(points: scene.layout.points)
                swarm.step(1 / 60)
                #expect(zip(last, swarm.positions).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 40 })
            }
            // Every dot has arrived, and trails a swaying picture by less than a quarter of a second.
            let points = scene.layout.points
            #expect(swarm.positions.indices.allSatisfy { dot in
                let target = swarm.targetIndex[dot], gap = swarm.positions[dot] - points[target], moved = points[target] - trail[target]
                return hypot(gap.x, gap.y) < 1 + hypot(moved.x, moved.y)
            })
        }
    }
}
