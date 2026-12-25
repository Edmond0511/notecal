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
                    still.advance(to: .now, input: input, size: size)
                    still.draw(in: context, size: size, bleed: Self.bleed)
                }
                .id(fadeKey)
                .transition(.opacity)
            } else {
                TimelineView(.animation(paused: isResting || scenePhase == .background)) { timeline in
                    Canvas { context, size in
                        motion.advance(to: timeline.date, input: input, size: size)
                        motion.draw(in: context, size: size, bleed: Self.bleed)
                    }
                    .onChange(of: timeline.date) { isResting = motion.isSettled }
                }
                .onChange(of: input) { wake() }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in wake() }
                .onAppear { wake() }
                .onDisappear { isResting = true }
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : nil, value: fadeKey)
        .onChange(of: reduceMotion) { motion = DotFieldMotion() }
        .padding(-Self.bleed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Under Reduce Motion a new key cross-fades. Dragging a ruler keeps the key, so its many values never pile up.
    private var fadeKey: [String] {
        var key = ["\(stepIndex)", "\(shape.kind)"]
        if staggers || shape.kind == .symbol { key.append("\(shape)") }
        return key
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
