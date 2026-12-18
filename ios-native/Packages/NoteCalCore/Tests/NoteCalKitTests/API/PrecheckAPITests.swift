import Testing
@testable import NoteCalKit

extension NutritionAPITests {
    struct PrecheckAPITests {
        private static let failOpen = PrecheckResult(exists: false, providers: [])

        @Test func sendsNormalizedEmailAndDropsUnknownProviders() async {
            let client = stubClient(.http(200, #"{"exists":true,"providers":["google","github",3,"email","apple"]}"#))
            let result = await PrecheckAPI(client: client).precheck(email: "  Me@Example.COM\n")
            expectPost("auth-precheck", body: ["email": "me@example.com"])
            #expect(result == PrecheckResult(exists: true, providers: [.google, .email, .apple]))
        }

        @Test(arguments: [.http(500, #"{"exists":true}"#), .http(429, ""), .http(200, ""), .http(200, "[]"), .http(200, "{}"),
                          .failure(.notConnectedToInternet)] as [StubURLProtocol.Reply])
        func failsOpen(reply: StubURLProtocol.Reply) async {
            #expect(await PrecheckAPI(client: stubClient(reply)).precheck(email: "a@b.c") == Self.failOpen)
        }

        @Test(arguments: ["", "  ", "nope"]) func skipsTheRequestForNonEmails(email: String) async {
            #expect(await PrecheckAPI(client: stubClient(.never)).precheck(email: email) == Self.failOpen)
            #expect(StubURLProtocol.lastRequest == nil)
        }
    }
}
