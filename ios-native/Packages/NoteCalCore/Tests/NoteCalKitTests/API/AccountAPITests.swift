import Foundation
import Testing
@testable import NoteCalKit

extension NutritionAPITests {
    struct AccountAPITests {
        @Test(arguments: [#"{"success":true}"#, #"{"error":null}"#, ""]) func postsWithoutABody(reply: String) async throws {
            try await AccountAPI(client: stubClient(.http(200, reply))).deleteAccount()
            expectPost("account-delete", body: nil)
        }

        @Test func sendsTheAppleCode() async throws {
            try await AccountAPI(client: stubClient(.http(200, ""))).deleteAccount(appleCode: "code")
            expectPost("account-delete", body: ["appleCode": "code"])
        }

        @Test(arguments: [
            (.http(200, #"{"error":"Could not delete"}"#), .server(message: "Could not delete")),
            (.http(401, "{}"), .other(message: "Edge Function returned a non-2xx status code: 401", status: 401)),
            (.http(500, #"{"error":"boom"}"#), .other(message: "Edge Function returned a non-2xx status code: 500", status: 500)),
            (.failure(.notConnectedToInternet), .network),
        ] as [(StubURLProtocol.Reply, AccountAPIError)])
        func mapsErrors(reply: StubURLProtocol.Reply, expected: AccountAPIError) async {
            await #expect(throws: expected) { try await AccountAPI(client: stubClient(reply)).deleteAccount() }
        }

        @Test(arguments: [
            (.server(message: "Could not delete"), "Could not delete"),
            (.network, "Network error. Check your connection."),
            (.other(message: "Edge Function returned a non-2xx status code: 500", status: 500),
             "Edge Function returned a non-2xx status code: 500"),
        ] as [(AccountAPIError, String)])
        func errorsReadAsTheirMessage(error: AccountAPIError, message: String) {
            #expect((error as any Error).localizedDescription == message)
        }
    }
}
