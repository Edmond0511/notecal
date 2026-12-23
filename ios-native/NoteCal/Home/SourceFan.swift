import NoteCalKit
import SwiftUI

/// The sites read for an entry, as overlapping circles that slide out from behind "Thinking" and close as the value arrives.
struct SourceFan: View {
    static let size = 20.0
    static let spacing = 13.0
    private static let closedOffset = 24.0
    private static let behindWord = 40.0
    private static let fade = 28.0

    let sources: [LookupSource]
    let isOpen: Bool
    /// Free width between the food text and "Thinking".
    let room: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var width: Double { Self.size + Double(sources.count - 1) * Self.spacing }
    private var coversText: Bool { !sources.isEmpty && width > room }

    var body: some View {
        ZStack(alignment: .trailing) {
            ForEach(Array(sources.enumerated()), id: \.element.host) { index, source in
                icon(of: source)
                    .frame(width: Self.size, height: Self.size)
                    .clipShape(.circle)
                    .background(.white, in: .circle)
                    .overlay { Circle().strokeBorder(Color(white: 0.5).opacity(0.4), lineWidth: 0.5) }
                    .offset(x: isOpen || reduceMotion ? openOffset(index) : Self.closedOffset)
                    .transition(arrival(index))
            }
        }
        .blur(radius: isOpen || reduceMotion ? 0 : 5)
        .background(alignment: .trailing) { if coversText { textFade } }
        .opacity(isOpen ? 1 : 0)
        .animation(.smooth(duration: 0.4), value: isOpen)
        .animation(reduceMotion ? .smooth(duration: 0.4) : .spring(duration: 0.55, bounce: 0.3), value: sources)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Fades the food text into the page before it reaches the circles.
    private var textFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [Color(.systemGroupedBackground).opacity(0), Color(.systemGroupedBackground)], startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.fade)
            Color(.systemGroupedBackground)
        }
        .frame(width: width + Self.fade, height: Self.size + 4)
    }

    @ViewBuilder private func icon(of source: LookupSource) -> some View {
        if let image = source.icon.flatMap(UIImage.init(data:)) {
            Image(uiImage: image).resizable().scaledToFit()
                // This logo fills its square, so the circle would cut its letters.
                .padding(source.host == "fdc.nal.usda.gov" ? 2.5 : 0)
        } else {
            Image(systemName: "globe").resizable().scaledToFit().foregroundStyle(.gray).padding(2)
        }
    }

    private func openOffset(_ index: Int) -> Double { -Double(sources.count - 1 - index) * Self.spacing }

    private func arrival(_ index: Int) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.7).combined(with: .offset(x: Self.behindWord - openOffset(index))).combined(with: .opacity)
    }
}
