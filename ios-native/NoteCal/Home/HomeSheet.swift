import NoteCalKit
import SwiftUI

enum HomeSheet: Hashable, Identifiable {
    case settings, calendar, goals, barcode, photo, search, water, weight, savedEntries
    case entry(id: String)

    var id: Self { self }
    var isCamera: Bool { self == .barcode || self == .photo }
}

struct HomeSheetView: View {
    @Environment(AppSession.self) private var session
    let sheet: HomeSheet
    @Bindable var home: HomeState
    let sheetZoom: Namespace.ID

    var body: some View {
        switch sheet {
        case .settings, .goals: content.navigationTransition(.zoom(sourceID: sheet, in: sheetZoom))
        default: content
        }
    }

    @ViewBuilder private var content: some View {
        switch sheet {
        case .settings: SettingsView()
        case .calendar: CalendarSheet(selection: $home.day)
        case .goals: GoalsPopupView(date: home.day)
        case .barcode: BarcodeSheet(date: home.day)
        case .photo: FoodPhotoSheet { home.photoAnalysis.start(session: session, date: home.day, load: $0) }
        case .search: SearchSheet(date: home.day)
        case .water: WaterSheet(date: home.day, unit: home.settings.waterUnit ?? .ml)
        case .weight: WeightView(openToLog: true)
        case .savedEntries: SavedEntriesSheet(date: home.day)
        case .entry(let id): EntryDetailSheet(entryID: id)
        }
    }
}
