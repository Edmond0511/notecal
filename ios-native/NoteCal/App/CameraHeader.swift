import SwiftUI

/// The title and Close button floating over a full-screen camera.
struct CameraHeader: View {
    let title: String
    let onClose: () -> Void

    var body: some View {
        GlassIconButton("Close", "xmark", tint: nil, action: onClose)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                Text(title)
                    .font(.headline)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .padding(.horizontal, 20)
                    .frame(height: 44)
                    .glassEffect(.regular, in: .capsule)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal)
    }
}

struct CameraHint: View {
    let title: String
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: .capsule)
    }
}

/// Shown in place of the camera until the user allows it.
struct CameraAccessView: View {
    @Environment(\.openURL) private var openURL
    let canAsk: Bool
    let reason: String
    let deniedReason: String
    let onAsk: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Camera Access", systemImage: "camera")
        } description: {
            Text(canAsk ? reason : deniedReason)
        } actions: {
            Button(canAsk ? "Continue" : "Open Settings") {
                if canAsk { onAsk() } else if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.glassProminent)
        }
    }
}
