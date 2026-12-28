import Foundation
import NoteCalCore
import Testing

struct LookupNoticeTests {
    private let now = Date(timeIntervalSince1970: 1_768_465_800)

    private func entry(_ status: EntryStatus = .error, _ reason: Entry.ErrorReason? = nil, text: String = "egg", age: TimeInterval = 0) -> Entry {
        Entry(id: UUID().uuidString, date: "20260115", rawText: text, status: status, errorReason: reason, items: [],
              createdAt: now, updatedAt: now.addingTimeInterval(-age))
    }

    private func notice(_ entries: Entry...) -> LookupNotice? { LookupNotice(entries: entries, now: now) }

    @Test func onlyFoodThatCanBeRetriedCounts() {
        #expect(notice(entry(.ok), entry(.pending), entry(.error, .entitlement_required), entry(text: " ")) == nil)
        #expect(notice(entry(), entry(.error, .connection_lost), entry(.ok)) == .failed(count: 2))
    }

    @Test func limitsComeFirst() {
        #expect(notice(entry(), entry(.error, .minute_limit)) == .minuteLimit)
        #expect(notice(entry(.error, .minute_limit), entry(.error, .rate_limit)) == .dayLimit)
    }

    @Test func limitFromAnEarlierDayIsOver() {
        #expect(notice(entry(.error, .rate_limit, age: 2 * 86400)) == .failed(count: 1))
    }

    @Test func messageCountsFoods() {
        #expect(LookupNotice.failed(count: 1).message == "Couldn't look up 1 food. Tap to retry")
        #expect(LookupNotice.failed(count: 2).message == "Couldn't look up 2 foods. Tap to retry")
    }
}
