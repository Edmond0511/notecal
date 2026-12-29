import NoteCalKit
import SwiftUI

/// The dots behind the whole goal setup. Keep one alive for the whole flow, so the dots carry over from step to step.
struct DotField: View {
    /// Something in front of the dots, in the coordinates of the screen.
    struct Room: Equatable {
        let id: String
        var frame: CGRect
        /// How visible the dots behind it stay.
        var dim: Double
    }

    let shape: DotShape
    let stepIndex: Int
    /// Changes when the page does, also within one step.
    let page: Int
    let track: RulerTrack
    /// The value of the ruler, for a step whose water follows it.
    let level: Double
    let rooms: [Room]
    /// Where every shape but the sea belongs.
    let area: CGRect
    /// How visible the dots stay behind the controls at the bottom.
    let floor: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var motion = DotFieldMotion()
    @State private var isResting = false

    static func scale(in size: CGSize) -> Double { min(size.width / DotShape.area.width, size.height / DotShape.area.height) }

    var body: some View {
        let input = DotFieldMotion.Input(shape: shape, stepIndex: stepIndex, page: page, level: level, rooms: rooms, area: area, floor: floor)
        ZStack {
            if reduceMotion {
                Canvas { context, size in
                    let still = DotFieldMotion()
                    still.advance(to: .now, input: input, track: nil, size: size)
                    still.draw(in: context, size: size)
                }
                .id(fadeKey)
                .transition(.opacity)
            } else {
                TimelineView(.animation(paused: isResting || scenePhase == .background)) { timeline in
                    Canvas { context, size in
                        motion.advance(to: timeline.date, input: input, track: track, size: size)
                        motion.draw(in: context, size: size)
                    }
                    .onChange(of: timeline.date) { isResting = motion.isSettled }
                }
                .onChange(of: input) { wake() }
                .onAppear { wake() }
                .onDisappear { isResting = true }
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.25) : nil, value: fadeKey)
        .onChange(of: reduceMotion) { motion = DotFieldMotion() }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Under Reduce Motion a new key cross-fades. Dragging a ruler keeps the key, so its many values never pile up.
    private var fadeKey: [String] {
        shape.kind == .sea ? ["\(stepIndex)", "\(page)"] : ["\(stepIndex)", "\(shape)"]
    }

    private func wake() {
        motion.isSettled = false
        isResting = false
    }
}

struct DotRoomKey: PreferenceKey {
    struct Item {
        let id: String, bounds: Anchor<CGRect>, dim: Double, inset: CGSize
    }

    static let defaultValue: [Item] = []
    static func reduce(value: inout [Item], nextValue: () -> [Item]) { value += nextValue() }
}

extension View {
    /// Dims the dots behind this view. A large font needs an inset, because its line is taller than its digits.
    func dotRoom(_ id: String, dim: Double, inset: CGSize = CGSize(width: -10, height: -8)) -> some View {
        anchorPreference(key: DotRoomKey.self, value: .bounds) { [DotRoomKey.Item(id: id, bounds: $0, dim: dim, inset: inset)] }
    }
}
