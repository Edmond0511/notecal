import NoteCalKit
import SwiftData
import SwiftUI

struct WeightView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\WeightEntryRecord.date, order: .reverse), SortDescriptor(\WeightEntryRecord.createdAt, order: .reverse)])
    private var records: [WeightEntryRecord]
    @Query private var goals: [GoalsRecord]
    @State private var units = UnitSystem.metric
    @State private var range = WeightChart.Range.month
    @State private var form: FormTarget?
    @State private var preview: WeightPhoto?
    @State private var deletingID: String?
    @State private var errorMessage: String?

    /// Opens the log form first; closing it shows this screen.
    init(openToLog: Bool = false) { _form = State(initialValue: openToLog ? .log : nil) }

    private enum FormTarget: Identifiable {
        case log, edit(WeightEntry)

        var entry: WeightEntry? { if case .edit(let entry) = self { entry } else { nil } }
        var id: String { entry?.id ?? "log" }
    }

    var body: some View {
        // Values, because a record deleted by a sync must not be read again.
        let entries = records.map(\.value)
        NavigationStack {
            List {
                Section("Weight Progress") {
                    Picker("Range", selection: $range) {
                        ForEach(WeightChart.Range.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    WeightChart(entries: entries, range: range, units: units, targetKg: goals.first?.targetWeightKg)
                }
                if !entries.isEmpty {
                    Section("History") {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            row(entry, previousKg: entries.indices.contains(index + 1) ? entries[index + 1].weightKg : nil)
                        }
                    }
                }
            }
            .navigationTitle("Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { unitPicker }
            }
            .safeAreaInset(edge: .bottom) {
                Button { form = .log } label: { Text("Log Weight").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding()
                    .background(.bar)
            }
        }
        // A sync can change the preferred units.
        .task(id: session.firstSyncDone) { loadUnits() }
        .sheet(item: $form) { target in
            WeightForm(entry: target.entry, units: units) { delete($0) }
        }
        .fullScreenCover(item: $preview) { WeightPhotoPreview(photo: $0) }
        .weightDeleteAlert(id: $deletingID) { delete($0) }
        .weightErrorAlert($errorMessage)
    }

    private var unitPicker: some View {
        Picker("Units", selection: Binding { units } set: { setUnits($0) }) {
            ForEach([UnitSystem.metric, .imperial], id: \.self) { Text(WeightFormat.unit($0)) }
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private func row(_ entry: WeightEntry, previousKg: Double?) -> some View {
        HStack {
            Button { form = .edit(entry) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(WeightFormat.text(entry.weightKg, units)) \(WeightFormat.unit(units))").font(.headline)
                        if let delta = WeightFormat.delta(entry.weightKg, previous: previousKg, units) {
                            Text(delta).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Text(WeightFormat.dateLabel(entry.date)).font(.subheadline).foregroundStyle(.secondary)
                    if let note = entry.note { Text(note).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            if let photo = entry.photoReferences.first {
                Button { preview = .stored(photo) } label: {
                    WeightPhotoImage(photo: .stored(photo))
                        .frame(width: 44, height: 44)
                        .clipShape(.rect(cornerRadius: 8))
                }
                .accessibilityLabel("Progress Photos")
                if entry.photoReferences.count > 1 {
                    Text("+\(entry.photoReferences.count - 1)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .buttonStyle(.plain)
        .swipeActions(allowsFullSwipe: false) {
            // Not a destructive role, which would remove the row before the user confirms.
            Button("Delete", systemImage: "trash") { deletingID = entry.id }.tint(.red)
        }
    }

    private func loadUnits() {
        do { units = try SettingsStore(session: session)?.current().preferredUnits ?? units } catch { errorMessage = error.localizedDescription }
    }

    private func setUnits(_ newUnits: UnitSystem) {
        units = newUnits
        Task {
            do { try await SettingsStore(session: session)?.setPreferredUnits(newUnits) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func delete(_ id: String) {
        Task {
            do { try await WeightStore(session: session)?.delete(id: id) } catch { errorMessage = error.localizedDescription }
        }
    }
}

extension View {
    func weightDeleteAlert(id: Binding<String?>, delete: @escaping (String) -> Void) -> some View {
        alert("Delete Entry", isPresented: Binding { id.wrappedValue != nil } set: { if !$0 { id.wrappedValue = nil } }, presenting: id.wrappedValue) { id in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { delete(id) }
        } message: { _ in Text("Remove this weight entry?") }
    }

    func weightErrorAlert(_ message: Binding<String?>) -> some View {
        alert("Something went wrong", isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }) {} message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
