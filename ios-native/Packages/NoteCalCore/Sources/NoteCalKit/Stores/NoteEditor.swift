import Foundation
import NoteCalCore
import Observation
import os

/// The text of one day's note while it is on screen.
@MainActor @Observable public final class NoteEditor {
    /// Must save before its first suspension, as `EntryStore` does.
    public typealias Write = @MainActor (_ content: String) async throws -> Void

    private static let logger = Logger(subsystem: "NoteCal", category: "editor")

    public private(set) var text: String
    /// Turning this on also drops a lookup that is already waiting.
    @ObservationIgnored public var enterOnly = false

    @ObservationIgnored private let save: Write
    @ObservationIgnored private let apply: Write
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var lookup: Task<Void, Never>?
    /// Edits that have not reached the store.
    @ObservationIgnored private var unsaved = 0

    /// `save` only stores the note. `apply` also updates the day's entries.
    public init(text: String = "", sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                save: @escaping Write, apply: @escaping Write) {
        (self.text, self.sleep, self.save, self.apply) = (text, sleep, save, apply)
    }

    public func edit(_ newText: String) {
        guard newText != text else { return }
        let delay = NoteEditing.lookupDelay(from: text, to: newText, enterOnly: enterOnly)
        text = newText
        lookup?.cancel()
        write(using: delay == .zero ? apply : save)
        guard let delay, delay > .zero else { return }
        // Holds the editor, so a lookup still happens when the page scrolls away.
        lookup = Task {
            do {
                try await sleep(delay)
                try Task.checkCancellation()
            } catch { return }
            if !enterOnly { write(using: apply) }
        }
    }

    /// Adds a finished line and looks it up now, whatever `enterOnly` says.
    public func addLine(_ line: String) {
        var lines = text.components(separatedBy: "\n")
        if lines.last?.allSatisfy(\.isWhitespace) == true { lines.removeLast() }
        text = (lines + [line, ""]).joined(separator: "\n")
        lookup?.cancel()
        write(using: apply)
    }

    /// Shows changes made elsewhere, such as a sync or logged water. Newer typing wins.
    public func storeChanged(to content: String) {
        guard unsaved == 0, content != text else { return }
        lookup?.cancel()
        text = content
    }

    private func write(using work: @escaping Write) {
        unsaved += 1
        Task { [text] in
            unsaved -= 1
            do { try await work(text) } catch { Self.logger.error("Could not save the note: \(error.localizedDescription)") }
        }
    }
}
