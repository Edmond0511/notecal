import SafariServices
import SwiftUI

extension Color {
    static let authAccent = Color(red: 0x1A / 255, green: 0x68 / 255, blue: 0x72 / 255)
}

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
            .background(filled ? Color.primary : Color(.secondarySystemBackground), in: .capsule)
            .opacity(configuration.isPressed || !isEnabled ? 0.6 : 1)
    }
}

struct AuthErrorLabel: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onAppear { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    }
}

struct LegalFooter: View {
    var showsAttribution = false

    var body: some View {
        VStack(spacing: 8) {
            Text("By continuing you agree to our [Terms](https://notecal.app/terms) · [Privacy](https://notecal.app/privacy)")
            if showsAttribution { Text("[Powered by fatsecret Platform API](https://platform.fatsecret.com)") }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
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
