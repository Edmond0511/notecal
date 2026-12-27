import NoteCalCore
import NoteCalKit
import Observation

/// Shared by the header, the toolbar and every day page.
@MainActor @Observable final class HomeState {
    var today = DayKeys.key(for: .now)
    var day = DayKeys.key(for: .now)
    var settings = AppSettings()
    var isEditing = false
    var toolbarHeight = 0.0
    var sheet: HomeSheet?
    var showsPaywall = false
    /// Of the pages on screen.
    @ObservationIgnored var editors: [DayKey: NoteEditor] = [:]

    let dictation: DictationSession
    private(set) var dictationDay: DayKey?
    private(set) var dictatedLines = 0

    init(listener: any SpeechListening = AppleSpeechListener()) { dictation = DictationSession(listener: listener) }

    /// `onLine` also gets the day that was on screen at the start.
    func startDictation(onLine: @escaping @MainActor (String, DayKey) -> Void) {
        guard !dictation.isActive else { return }
        let day = day
        dictationDay = day
        dictation.start { [weak self] line in
            onLine(line, day)
            self?.dictatedLines += 1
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
