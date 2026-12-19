import GoogleSignIn
import NoteCalKit
import SwiftUI

@main
struct NoteCalApp: App {
    @State private var session = Result { AppSession(config: try NoteCalConfig()) }

    var body: some Scene {
        WindowGroup {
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
}
