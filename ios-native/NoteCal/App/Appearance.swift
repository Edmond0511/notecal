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

/// Kept on the device, not in the account, so it also covers the signed-out pages.
enum AppearanceSetting: String, CaseIterable {
    static let key = "appearance"

    case system, light, dark

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

struct AppearanceApplier: UIViewRepresentable {
    @AppStorage(AppearanceSetting.key) private var appearance = AppearanceSetting.system

    func makeUIView(context: Context) -> WindowStyler { WindowStyler() }
    func updateUIView(_ view: WindowStyler, context: Context) { view.style = appearance.style }

    /// Sets the whole window, because `preferredColorScheme(nil)` can leave an open sheet in the old mode.
    final class WindowStyler: UIView {
        var style = UIUserInterfaceStyle.unspecified { didSet { window?.overrideUserInterfaceStyle = style } }

        override func didMoveToWindow() { window?.overrideUserInterfaceStyle = style }
    }
}
