import SwiftUI

extension Color {
    /// Text and icons on the accent color.
    static let onAccent = Color(.systemBackground)
    /// Lighter in dark, where small red text is too dim on a raised card.
    static let errorText = Color(light: .red, dark: .red.mix(with: .white, by: 0.35))
    /// The tint of `Glass.raised`.
    static let raisedGlass = Color(light: .white.opacity(0.7), dark: .clear)

    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { UIColor($0.userInterfaceStyle == .dark ? dark : light) })
    }
}

extension Glass {
    /// Whitened in light, where plain glass turns grey in a short sheet. Plain in dark.
    static let raised = Glass.regular.tint(.raisedGlass)
}

extension View {
    /// Replaces `.buttonStyle(.glassProminent)`, which keeps a white label on the white dark mode accent.
    func mainActionStyle() -> some View { buttonStyle(MainActionStyle()) }
}

private struct MainActionStyle: PrimitiveButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            if colorScheme == .dark {
                configuration.label.foregroundStyle(isEnabled ? Color.black : .secondary)
            } else {
                configuration.label
            }
        }
        .buttonStyle(.glassProminent)
    }
}
