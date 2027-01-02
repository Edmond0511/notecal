import Foundation
import Testing
@testable import NoteCalCore

@Test func feedbackEmailSurvivesARoundTrip() throws {
    let url = FeedbackEmail.url(appVersion: "3.1.0", iOSVersion: "26.2", deviceModel: "iPhone18,3")
    let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(parts.scheme == "mailto")
    #expect(parts.path == "support@notecal.app")
    #expect(parts.queryItems == [
        URLQueryItem(name: "subject", value: "NoteCal feedback"),
        URLQueryItem(name: "body", value: "\r\n\r\n\r\nNoteCal 3.1.0\r\niOS 26.2\r\niPhone18,3"),
    ])
}

@Test func feedbackEmailEncodesSpacesAndLineBreaksForMailApps() {
    let url = FeedbackEmail.url(appVersion: "3.1.0", iOSVersion: "26.2", deviceModel: "iPhone18,3").absoluteString
    #expect(url.contains("subject=NoteCal%20feedback"))
    #expect(url.contains("NoteCal%203.1.0%0D%0AiOS%2026.2%0D%0A"))
    #expect(!url.contains("+"))
}
