import NoteCalKit
import SwiftUI

struct FeedbackRow: View {
    let appVersion: String

    @Environment(\.openURL) private var openURL
    @State private var showsNoMailApp = false

    var body: some View {
        Button {
            let url = FeedbackEmail.url(appVersion: appVersion, iOSVersion: UIDevice.current.systemVersion, deviceModel: Self.deviceModel)
            openURL(url) { if !$0 { showsNoMailApp = true } }
        } label: {
            Label { Text("Send Feedback") } icon: { SettingsIcon.mail }.foregroundStyle(Color.primary)
        }
        .alert("No Mail App", isPresented: $showsNoMailApp) {
            Button("Copy Address") { UIPasteboard.general.string = FeedbackEmail.address }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Write to us at \(FeedbackEmail.address).")
        }
    }

    /// Apple's hardware identifier, such as "iPhone18,3".
    private static var deviceModel: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
