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
    /// Set while a calculation page is on screen.
    var stage: DotStage?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var motion = DotFieldMotion()
    @State private var isResting = false

    // A canvas cuts off at its bounds, and the wave runs past them.
    private static let bleed = 140.0
    /// The last calculation page reaches far below the ring that its dots turn into.
    private var bleedBelow: Double { shape.kind == .ring ? 500 : Self.bleed }

    var body: some View {
        let input = DotFieldMotion.Input(shape: shape, stepIndex: stepIndex, tilt: tilt, staggers: staggers, waveSpeed: waveSpeed, stage: stage)
        ZStack {
            if reduceMotion {
                Canvas { context, size in
                    let still = DotFieldMotion()
                    let area = area(in: size)
                    still.advance(to: .now, input: input, size: area)
                    still.draw(in: inset(context), size: area)
                }
                .id(fadeKey)
                .transition(.opacity)
            } else {
                TimelineView(.animation(paused: isResting || scenePhase == .background)) { timeline in
                    Canvas { context, size in
                        let area = area(in: size)
                        motion.advance(to: timeline.date, input: input, size: area)
                        motion.draw(in: inset(context), size: area)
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
        .padding([.horizontal, .top], -Self.bleed)
        .padding(.bottom, -bleedBelow)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func area(in canvas: CGSize) -> CGSize {
        CGSize(width: canvas.width - 2 * Self.bleed, height: canvas.height - Self.bleed - bleedBelow)
    }

    private func inset(_ context: GraphicsContext) -> GraphicsContext {
        var context = context
        context.translateBy(x: Self.bleed, y: Self.bleed)
        return context
    }

    /// Under Reduce Motion a new key cross-fades. Dragging a ruler keeps the key, so its many values never pile up.
    private var fadeKey: [String] {
        var key = ["\(stepIndex)", "\(shape.kind)"]
        if staggers || [.symbol, .ring, .balls].contains(shape.kind) { key.append("\(shape)") }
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
