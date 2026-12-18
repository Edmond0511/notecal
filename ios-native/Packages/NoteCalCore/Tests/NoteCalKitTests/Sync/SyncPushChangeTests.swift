import Foundation
import NoteCalCore
import Testing
@testable import NoteCalKit

@Suite struct SyncPushChangeTests {
    @Test func weightChangesIgnoreHealthFields() {
        let old = WeightEntry(id: "w", date: "20260115", weightKg: 80, createdAt: .now)
        var new = old
        (new.source, new.healthSampleId) = (.health, "h")
        #expect(!SyncChange.needsPush(from: old, to: new))
        new.photoUris = ["a.jpg"]
        #expect(SyncChange.needsPush(from: old, to: new))
    }
}
