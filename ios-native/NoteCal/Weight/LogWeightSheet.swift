import NoteCalKit
import SwiftData
import SwiftUI

/// The log form on its own, without the Weight screen behind it.
struct LogWeightSheet: View {
    let session: AppSession
    @Query(sort: [SortDescriptor(\WeightEntryRecord.date, order: .reverse), SortDescriptor(\WeightEntryRecord.createdAt, order: .reverse)])
    private var records: [WeightEntryRecord]
    @Query private var goals: [GoalsRecord]
    @State private var units: UnitSystem
    @State private var errorMessage: String?

    /// Reads the units before the form appears, because a later change would slide its ruler.
    init(session: AppSession) {
        self.session = session
        _units = State(initialValue: (try? SettingsStore(session: session)?.current().preferredUnits) ?? .metric)
    }

    var body: some View {
        WeightForm(entry: nil, history: records.map(\.value), profileKg: goals.first?.weightKg, units: $units) { _ in }
            .onChange(of: units) { save(units) }
            .weightErrorAlert($errorMessage)
    }

    private func save(_ units: UnitSystem) {
        Task {
            do { try await SettingsStore(session: session)?.setPreferredUnits(units) } catch { errorMessage = error.localizedDescription }
        }
    }
}
