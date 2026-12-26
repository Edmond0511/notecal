import Foundation
@testable import NoteCalCore
import Testing

@Suite struct CameraZoomTests {
    @Test func offersEveryLensAndTwoTimes() {
        #expect(CameraZoom(range: 0.5...60, lenses: [1, 4]).steps == [0.5, 1, 2, 4])
        #expect(CameraZoom(range: 0.5...60, lenses: [1, 2]).steps == [0.5, 1, 2])
        #expect(CameraZoom(range: 1...16, lenses: []).steps == [1, 2])
        #expect(CameraZoom(range: 1...1, lenses: []).steps == [1])
    }

    @Test func staysInRange() {
        let zoom = CameraZoom(range: 0.5...60, lenses: [1, 4])
        #expect(zoom.clamped(0.1) == 0.5 && zoom.clamped(1.4) == 1.4 && zoom.clamped(40) == 10)
    }

    @Test(arguments: [(0.5, 0.5), (0.9, 0.5), (0.96, 1), (1.4, 1), (3.9, 2), (9, 4)])
    func findsTheStepOfAZoom(zoom: Double, step: Double) {
        #expect(CameraZoom(range: 0.5...60, lenses: [1, 4]).step(for: zoom) == step)
    }

    @Test(arguments: [(1.0, 2.0), (1, 0.5), (0.5, 4), (1.9, 2)])
    func glidesTakeTheSameTime(start: Double, end: Double) {
        let growth = pow(2, CameraZoom.glideRate(from: start, to: end) * CameraZoom.glideDuration)
        #expect(abs(growth - max(start, end) / min(start, end)) < 0.0001)
    }

    @Test(arguments: [(0.5, "0.5×"), (1.0, "1×"), (1.44, "1.4×"), (4.0, "4×")])
    func spellsAZoom(zoom: Double, text: String) { #expect(CameraZoom.text(zoom) == text) }
}
