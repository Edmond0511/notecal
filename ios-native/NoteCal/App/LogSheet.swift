import SwiftUI

/// A sheet of cards as tall as its content, with one main action.
struct LogSheet<Content: View, Trailing: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let actionTitle: String
    let isDisabled: Bool
    let action: () -> Void
    private let content: Content
    private let trailing: Trailing
    @State private var contentHeight = 420.0
    @State private var barHeight = 82.0

    init(_ title: String, actionTitle: String, isDisabled: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content,
         @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        (self.title, self.actionTitle, self.isDisabled, self.action) = (title, actionTitle, isDisabled, action)
        (self.content, self.trailing) = (content(), trailing())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) { content }
                    .padding(.horizontal)
                    .padding(.top, 8)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { GlassIconButton("Close", "xmark") { dismiss() } }
                    .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .primaryAction) { trailing }
                    .sharedBackgroundVisibility(.hidden)
            }
            .safeAreaBar(edge: .bottom) {
                Button(action: action) { Text(actionTitle).frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(isDisabled)
                    .padding()
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { barHeight = $0 }
            }
        }
        // The title bar is 76 points tall.
        .presentationDetents([.height(contentHeight + barHeight + 76)])
        .presentationBackground(Color(.systemGroupedBackground))
    }
}

/// The toolbar's own glass turns flat grey in a short sheet.
struct GlassIconButton: View {
    let title: String
    let symbol: String
    let size: Double
    let tint: Color?
    let action: () -> Void

    /// Over a camera, `tint` is nil so the glass follows the picture.
    init(_ title: String, _ symbol: String, size: Double = 44, tint: Color? = .white.opacity(0.7), action: @escaping () -> Void) {
        (self.title, self.symbol, self.size, self.tint, self.action) = (title, symbol, size, tint, action)
    }

    var body: some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .font(.title3)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: size, height: size)
            .contentShape(.circle)
            .glassEffect(.regular.tint(tint).interactive(), in: .circle)
            .buttonStyle(.plain)
    }
}
