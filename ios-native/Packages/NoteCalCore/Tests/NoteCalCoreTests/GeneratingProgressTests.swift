import Testing
@testable import NoteCalCore

@Suite struct GeneratingProgressTests {
    @Test func everyPhaseAddsTwentyPercent() {
        #expect(abs(GeneratingProgress.duration - 7.9) < 0.0001)
        #expect([0, 0.35, 0.7, 1.75, 3.2, 5.1, 7.9, 60].map { GeneratingProgress(elapsed: $0).percent } == [0, 10, 20, 40, 60, 80, 100, 100])
    }

    @Test func phasesFinishInOrder() {
        let progress = GeneratingProgress(elapsed: 2)
        #expect(progress.phase == .protein && !progress.isDone)
        #expect(GeneratingPhase.allCases.map(progress.state) == [.done, .done, .active, .pending, .pending])
        let end = GeneratingProgress(elapsed: 7.91)
        #expect(end.isDone && GeneratingPhase.allCases.allSatisfy { end.state(of: $0) == .done })
    }

    @Test func messagesRotateAndStopAtTheLast() {
        #expect(GeneratingProgress(elapsed: 0).message == "Estimating your basal metabolic rate…")
        #expect(GeneratingProgress(elapsed: 5.1 + 0.95).message == "Applying activity multiplier…")
        #expect(GeneratingProgress(elapsed: 7.89).message == "Calculating total daily energy needs…")
    }
}
