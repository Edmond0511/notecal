import GoogleSignIn
import NoteCalKit
import SwiftUI

@main
struct NoteCalApp: App {
    @State private var session = Result { AppSession(config: try NoteCalConfig()) }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if CommandLine.arguments.contains("-preview-home") {
                    HomePreview()
                } else {
                    content
                }
                #else
                content
                #endif
            }
            .background { AppearanceApplier() }
        }
    }

    @ViewBuilder private var content: some View {
        switch session {
        case .success(let session):
            RootView()
                .environment(session)
                .onOpenURL { _ = GIDSignIn.sharedInstance.handle($0) }
        case .failure(let error):
            LaunchErrorView(title: "Invalid app configuration", message: String(describing: error))
        }
    }
}
