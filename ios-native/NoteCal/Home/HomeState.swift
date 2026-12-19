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
    let photoAnalysis = PhotoAnalysis()

    /// At midnight and after a time zone change. Moves along with today, but not away from a note being edited.
    func refreshToday() {
        let newToday = DayKeys.key(for: .now)
        if day == today, !isEditing { day = newToday }
        today = newToday
    }

    func move(days: Int) { day = DayKeys.adding(days: days, to: day) ?? day }
}
