import SwiftUI

struct LaunchErrorView: View {
    let title: String
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            if let retry { Button("Retry", action: retry) }
        }
    }
}

#Preview {
    LaunchErrorView(title: "Could not open your data", message: "The file is locked.") {}
}
