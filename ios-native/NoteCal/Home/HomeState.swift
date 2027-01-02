import NoteCalCore
import NoteCalKit
import Observation

enum HomePaywall: Identifiable {
    case plans, ranOut
    /// Opened by itself, so it counts for the day.
    case blockedLine

    var id: Self { self }
}

/// Shared by the header, the toolbar and every day page.
@MainActor @Observable final class HomeState {
    var today = DayKeys.key(for: .now)
    var day = DayKeys.key(for: .now)
    var settings = AppSettings()
    var isEditing = false
    var toolbarHeight = 0.0
    var sheet: HomeSheet?
    var paywall: HomePaywall?
    var isMenuOpen = false
    /// Of the pages on screen.
    @ObservationIgnored var editors: [DayKey: NoteEditor] = [:]

    let listener: any SpeechListening
    let dictation: DictationSession
    private(set) var dictationDay: DayKey?
    private(set) var dictatedLines = 0

    init(listener: any SpeechListening = AppleSpeechListener()) {
        self.listener = listener
        dictation = DictationSession(listener: listener)
    }

    /// The line goes to the day on screen now. `storedEditor` is used when that day has left the screen by then.
    func startDictation(storedEditor: @escaping @MainActor (DayKey) -> NoteEditor?) {
        guard !dictation.isActive else { return }
        let day = day
        dictationDay = day
        dictation.start { [weak self] line in
            guard let self, let editor = editors[day] ?? storedEditor(day) else { return }
            editor.addLine(line)
            dictatedLines += 1
        }
    }

    func dictationText(on day: DayKey) -> DictationText? { day == dictationDay && dictation.isActive ? dictation.text : nil }

    /// Takes away a message such as "Didn't catch that".
    func dismissDictationMessage() {
        if !dictation.isActive { dictation.cancel() }
    }

    /// At midnight and after a time zone change. Moves along with today, but not away from a note being edited or dictated.
    func refreshToday() {
        let newToday = DayKeys.key(for: .now)
        if day == today, !isEditing, !dictation.isActive { day = newToday }
        today = newToday
    }
}
