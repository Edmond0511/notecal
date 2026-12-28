import SafariServices
import SwiftUI

extension Image {
    /// `Image(_:)` only finds images in an asset catalog.
    init(bundled name: String) { self.init(uiImage: UIImage(named: name) ?? UIImage()) }
}

struct AuthButtonStyle: ButtonStyle {
    static let height: CGFloat = 52

    var filled = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(filled ? Color(.systemBackground) : .primary)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .background(filled ? Color(.label) : Color(.secondarySystemBackground), in: .capsule)
            .opacity(configuration.isPressed || !isEnabled ? 0.6 : 1)
    }
}

struct AuthErrorLabel: View {
    let message: String
    @Environment(\.colorScheme) private var colorScheme
    @State private var hasAppeared = false

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline.weight(.medium))
            // Plain `.red` keeps its deeper shade on the glass sheet in light.
            .foregroundStyle(colorScheme == .dark ? AnyShapeStyle(Color.red.mix(with: .white, by: 0.35)) : AnyShapeStyle(.red))
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { hasAppeared = true }
            .sensoryFeedback(.error, trigger: hasAppeared)
    }
}

struct LegalFooter: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text("By continuing you agree to our [Terms](https://notecal.app/terms) · [Privacy](https://notecal.app/privacy)")
            .font(.caption)
            // A form footer is already grey, and dims `.secondary` a second time.
            .foregroundStyle(colorScheme == .dark ? AnyShapeStyle(Color(.secondaryLabel)) : AnyShapeStyle(.secondary))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .opensLinksInApp()
    }
}

extension View {
    func opensLinksInApp() -> some View { modifier(InAppLinks()) }
}

private struct InAppLinks: ViewModifier {
    @State private var page: URL?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                page = url
                return .handled
            })
            .sheet(isPresented: Binding { page != nil } set: { if !$0 { page = nil } }) {
                if let page { SafariView(url: page).ignoresSafeArea() }
            }
    }
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
