import Testing
@testable import NoteCalKit

extension NutritionAPITests {
    struct ReconcileAPITests {
        @Test func postsAnEmptyObject() async {
            #expect(await ReconcileAPI(client: stubClient(.http(200, #"{"status":"expired"}"#))).reconcile())
            expectPost("subscription-reconcile", body: [:])
        }

        @Test(arguments: [.http(401, "{}"), .http(500, ""), .failure(.notConnectedToInternet)] as [StubURLProtocol.Reply])
        func failuresReturnFalse(reply: StubURLProtocol.Reply) async {
            #expect(await ReconcileAPI(client: stubClient(reply)).reconcile() == false)
        }
    }
}
