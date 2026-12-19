import Testing
@testable import NoteCalKit

@MainActor final class NoteEditorTests {
    private var saved: [String] = []
    private var applied: [String] = []
    private let clock = HealthSyncClock()
    private lazy var editor = makeEditor()

    private func makeEditor() -> NoteEditor {
        NoteEditor(sleep: { [clock] in await clock.sleep($0) },
                   save: { [unowned self] in saved.append($0) }, apply: { [unowned self] in applied.append($0) })
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(20)) }

    @Test func savesEveryEditInOrder() async throws {
        editor.edit("e")
        editor.edit("eg")
        editor.edit("eg")
        try await eventually { saved.count == 2 }
        #expect(saved == ["e", "eg"] && applied.isEmpty)
    }

    @Test func storeChangesNeverRevertUnsavedTyping() async throws {
        editor.storeChanged(to: "rice")
        #expect(editor.text == "rice" && saved.isEmpty)
        editor.edit("rice, egg")
        editor.storeChanged(to: "rice")
        #expect(editor.text == "rice, egg")
        try await eventually { saved == ["rice, egg"] }
        editor.storeChanged(to: "rice, egg\n250ml water")
        #expect(editor.text == "rice, egg\n250ml water")
    }

    @Test func onlyTheLastEditIsLookedUp() async throws {
        editor.edit("banan")
        await clock.release(after: 1)
        try await eventually { applied == ["banan"] }
        editor.edit("banana,")
        while await clock.requested.count < 2 { await Task.yield() }
        editor.edit("banana, 2")
        await clock.release(after: 3)
        try await eventually { applied.count == 2 }
        try await settle()
        #expect(applied == ["banan", "banana, 2"])
        #expect(await clock.requested == [.milliseconds(1500), .milliseconds(2500), .milliseconds(2500)])
    }

    @Test func enterLooksUpNowAndDropsTheWait() async throws {
        editor.edit("banana")
        while await clock.requested.isEmpty { await Task.yield() }
        editor.edit("banana\n")
        try await eventually { applied == ["banana\n"] }
        await clock.release(after: 1)
        try await settle()
        #expect(applied == ["banana\n"] && saved == ["banana"])
    }

    @Test(arguments: [true, false]) func waitingLookupsAreDropped(byEnterOnlyMode: Bool) async throws {
        editor.edit("banana")
        try await eventually { saved.count == 1 }
        if byEnterOnlyMode { editor.enterOnly = true } else { editor.storeChanged(to: "rice") }
        await clock.release(after: 1)
        try await settle()
        #expect(applied.isEmpty)
    }
}
