import SwiftUI

enum PhotoToastState: Equatable {
    case analyzing, added(Int), failed(String)
}

struct PhotoToast: View {
    let state: PhotoToastState
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            switch state {
            case .analyzing:
                ProgressView()
                Text("Analyzing photo...")
                Button("Cancel", systemImage: "xmark", action: onDismiss).labelStyle(.iconOnly).foregroundStyle(.secondary)
            case .added(let count):
                statusIcon
                Text("Added \(count) item\(count == 1 ? "" : "s")")
            case .failed(let message):
                statusIcon
                Text(message)
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .capsule)
        .gesture(DragGesture(minimumDistance: 10).onEnded { if $0.translation.height > 60 || $0.velocity.height > 500 { onDismiss() } })
        .sensoryFeedback(.success, trigger: state) { _, new in
            if case .added = new { true } else { false }
        }
        .task(id: state) {
            guard state != .analyzing else { return }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            onDismiss()
        }
    }

    private var statusIcon: some View {
        let isAdded = if case .added = state { true } else { false }
        return Image(systemName: isAdded ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .foregroundStyle(isAdded ? .green : .orange)
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
    }
}

#Preview {
    VStack {
        PhotoToast(state: .analyzing) {}
        PhotoToast(state: .added(2)) {}
        PhotoToast(state: .failed("No food items identified")) {}
    }
}
