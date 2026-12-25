import NoteCalKit
import SwiftUI

/// The 900 dots of the goal setup. Keep one alive for the whole flow, so the dots carry over from step to step.
struct DotField: View {
    let shape: DotShape
    let stepIndex: Int
    let tilt: Double
    /// True while the loading numbers follow each other within one step.
    var staggers = false
    var waveSpeed = 0.35

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var motion = DotFieldMotion()
    @State private var isResting = false

    // A canvas cuts off at its bounds, and the wave runs past them.
    private static let bleed = 140.0

    var body: some View {
        let input = DotFieldMotion.Input(shape: shape, stepIndex: stepIndex, tilt: tilt, staggers: staggers, waveSpeed: waveSpeed)
        ZStack {
            if reduceMotion {
                Canvas { context, size in
                    let still = DotFieldMotion()
                    still.advance(to: .now, input: input)
                    still.draw(in: context, size: size, bleed: Self.bleed)
                }
                .id(String(describing: shape))
                .transition(.opacity)
            } else {
                TimelineView(.animation(paused: isResting || scenePhase == .background)) { timeline in
                    Canvas { context, size in
                        motion.advance(to: timeline.date, input: input)
                        motion.draw(in: context, size: size, bleed: Self.bleed)
                    }
                    .onChange(of: timeline.date) { isResting = motion.isSettled }
                }
                .onChange(of: input) { wake() }
                .onAppear { wake() }
                .onDisappear { isResting = true }
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : nil, value: shape)
        .padding(-Self.bleed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func wake() {
        motion.isSettled = false
        isResting = false
    }
}

#Preview {
    DotField(shape: .number("28"), stepIndex: 1, tilt: 0)
        .frame(height: 420)
}
