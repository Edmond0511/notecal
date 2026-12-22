import NoteCalKit
import SwiftUI

/// The sites read for an entry, as overlapping circles that slide out from behind "Thinking" and close as the value arrives.
struct SourceFan: View {
    static let size = 16.0
    static let spacing = 10.0
    private static let closedOffset = 24.0
    private static let behindWord = 40.0

    let sources: [LookupSource]
    let isOpen: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How many circles fit in `room` points.
    static func capacity(in room: Double) -> Int { room < size ? 0 : 1 + Int((room - size) / spacing) }

    var body: some View {
        ZStack(alignment: .trailing) {
            ForEach(Array(sources.enumerated()), id: \.element.host) { index, source in
                icon(of: source)
                    .frame(width: Self.size, height: Self.size)
                    .clipShape(.circle)
                    .background(.white, in: .circle)
                    .overlay { Circle().strokeBorder(.black.opacity(0.08), lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
                    .offset(x: isOpen || reduceMotion ? openOffset(index) : Self.closedOffset)
                    .transition(arrival(index))
            }
        }
        .blur(radius: isOpen || reduceMotion ? 0 : 5)
        .opacity(isOpen ? 1 : 0)
        .animation(.smooth(duration: 0.4), value: isOpen)
        .animation(reduceMotion ? .smooth(duration: 0.4) : .spring(duration: 0.55, bounce: 0.3), value: sources)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func icon(of source: LookupSource) -> some View {
        if let image = source.icon.flatMap(UIImage.init(data:)) {
            Image(uiImage: image).resizable().scaledToFit()
                // This logo fills its square, so the circle would cut its letters.
                .padding(source.host == "fdc.nal.usda.gov" ? 2 : 0)
        } else {
            Image(systemName: "globe").resizable().scaledToFit().foregroundStyle(.gray).padding(2)
        }
    }

    private func openOffset(_ index: Int) -> Double { -Double(sources.count - 1 - index) * Self.spacing }

    private func arrival(_ index: Int) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .offset(x: Self.behindWord - openOffset(index))).combined(with: .opacity)
    }
}
