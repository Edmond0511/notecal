import SwiftUI

enum PhotoToastState: Equatable {
    case analyzing, added(Int), failed(String)
}

struct PhotoToast: View {
    let state: PhotoToastState
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            switch state {
            case .analyzing:
                ProgressView()
                Text("Analyzing photo...")
                Button("Cancel", systemImage: "xmark", action: onDismiss).labelStyle(.iconOnly).foregroundStyle(.secondary)
            case .added(let count):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Added \(count) item\(count == 1 ? "" : "s")")
            case .failed(let message):
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                Text(message)
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: .capsule)
        .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
        .gesture(DragGesture(minimumDistance: 10).onEnded { if $0.translation.height > 30 { onDismiss() } })
        .task(id: state) {
            guard state != .analyzing else { return }
            // The sheet stays open behind a success, so it gets out of the way sooner.
            var seconds = 3.0
            if case .added = state {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                seconds = 1.5
            }
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            onDismiss()
        }
    }
}

#Preview {
    VStack {
        PhotoToast(state: .analyzing) {}
        PhotoToast(state: .added(2)) {}
        PhotoToast(state: .failed("No food items identified")) {}
    }
}
