import Foundation
import Testing
@testable import NoteCalKit

struct NoteCalConfigTests {
    private let valid = [
        "SUPABASE_URL": "https://stub.supabase.co", "SUPABASE_ANON_KEY": "anon", "REVENUECAT_IOS_KEY": "rc",
        "GOOGLE_IOS_CLIENT_ID": "ios", "GOOGLE_WEB_CLIENT_ID": "web",
    ]

    private func config(_ plist: [String: String]) throws -> NoteCalConfig {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).bundle")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        try PropertyListEncoder().encode(plist).write(to: url.appending(path: "Info.plist"))
        return try NoteCalConfig(bundle: #require(Bundle(url: url)))
    }

    @Test func readsAllKeys() throws {
        #expect(try config(valid) == NoteCalConfig(
            supabaseURL: URL(string: "https://stub.supabase.co")!, supabaseAnonKey: "anon", revenueCatKey: "rc",
            googleIOSClientID: "ios", googleWebClientID: "web"
        ))
    }

    @Test(arguments: ["SUPABASE_URL", "SUPABASE_ANON_KEY", "REVENUECAT_IOS_KEY", "GOOGLE_IOS_CLIENT_ID", "GOOGLE_WEB_CLIENT_ID"])
    func namesTheMissingOrEmptyKey(key: String) {
        #expect(throws: NoteCalConfigError.missingKey(key)) { try config(valid.filter { $0.key != key }) }
        #expect(throws: NoteCalConfigError.missingKey(key)) { try config(valid.merging([key: ""]) { $1 }) }
    }

    @Test func rejectsAURLTruncatedByAnXcconfigComment() {
        #expect(throws: NoteCalConfigError.invalidURL("https:")) { try config(valid.merging(["SUPABASE_URL": "https:"]) { $1 }) }
    }
}
