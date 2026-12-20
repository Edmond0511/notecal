import Foundation
import Testing
@testable import NoteCalCore

struct DayKeysTests {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    @Test func usesTheLocalDayNotUTC() {
        let lateEvening = Date(timeIntervalSince1970: 1_767_225_600 - 3600)
        #expect(DayKeys.key(for: lateEvening, calendar: calendar("UTC")) == "20251231")
        #expect(DayKeys.key(for: lateEvening, calendar: calendar("Asia/Tokyo")) == "20260101")
        #expect(DayKeys.key(for: lateEvening, calendar: calendar("America/Los_Angeles")) == "20251231")
    }

    @Test func roundTripsAndShifts() {
        let la = calendar("America/Los_Angeles")
        #expect(DayKeys.date(from: "20260308", calendar: la).map { DayKeys.key(for: $0, calendar: la) } == "20260308")
        #expect(DayKeys.adding(days: 1, to: "20260228", calendar: la) == "20260301")
        #expect(DayKeys.adding(days: -1, to: "20260101", calendar: la) == "20251231")
        #expect(DayKeys.days(from: "20260307", to: "20260310", calendar: la) == 3)
        #expect(DayKeys.days(from: "20260310", to: "20260307", calendar: la) == -3)
    }

    @Test func rejectsMalformedKeys() {
        #expect(DayKeys.date(from: "2026-01-01") == nil)
        #expect(DayKeys.date(from: "") == nil)
        #expect(DayKeys.adding(days: 1, to: "abc") == nil)
    }

    @Test func recordIDsAreEpochMillisAndNeverRepeat() {
        let ids = RecordIDs(now: { Date(timeIntervalSince1970: 1_767_225_600.1239) })
        #expect(ids.next() == "1767225600123")
        #expect(ids.next() == "1767225600124")
        #expect(ids.next() == "1767225600125")
    }
}

struct DayKeysCalendarTests {
    @Test func defaultCalendarIsGregorianInTheLocalTimeZone() {
        #expect(DayKeys.calendar.identifier == .gregorian && DayKeys.calendar.timeZone == .current)
    }

    @Test func aBuddhistCalendarWouldWriteTheWrongYear() {
        let noon = Date(timeIntervalSince1970: 1_797_681_600)
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "UTC")!
        var gregorian = DayKeys.calendar
        gregorian.timeZone = TimeZone(identifier: "UTC")!
        #expect(DayKeys.key(for: noon, calendar: buddhist) == "25691219")
        #expect(DayKeys.key(for: noon, calendar: gregorian) == "20261219")
    }
}
