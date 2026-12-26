import SwiftUI

/// Floats at the top left of a full-screen camera.
struct CameraCloseButton: View {
    let action: () -> Void

    var body: some View {
        GlassIconButton("Close", "xmark", tint: nil, action: action)
            .frame(maxWidth: .infinity, alignment: .leading)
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
            .mainActionStyle()
        }
    }
}
