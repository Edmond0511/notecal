import NoteCalKit
import SwiftData
import SwiftUI

struct WeightView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: [SortDescriptor(\WeightEntryRecord.date, order: .reverse), SortDescriptor(\WeightEntryRecord.createdAt, order: .reverse)])
    private var records: [WeightEntryRecord]
    @Query private var goals: [GoalsRecord]
    @State private var units = UnitSystem.metric
    @State private var unitChanges = 0
    @State private var range = WeightSeries.Range.month
    @State private var selectedDate: Date?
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
                if entries.isEmpty {
                    ContentUnavailableView("No Weight Yet", systemImage: "scalemass", description: Text("Log your first weight to see your progress."))
                        .listRowBackground(Color.clear)
                } else {
                    progress(WeightSeries(entries: entries, range: range, units: units, goals: goals.first?.value))
                    Section("History") {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            row(entry, previousKg: entries.indices.contains(index + 1) ? entries[index + 1].weightKg : nil)
                        }
                    }
                }
            }
            .contentMargins(.top, 8, for: .scrollContent)
            .navigationTitle("Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
            }
            .safeAreaBar(edge: .bottom) {
                Button { form = .log } label: { Text("Log Weight").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .padding()
            }
        }
        // A sync can change the preferred units.
        .task(id: session.firstSyncDone) { loadUnits() }
        .sheet(item: $form) { target in
            WeightForm(entry: target.entry, history: entries, profileKg: goals.first?.weightKg,
                       units: Binding { units } set: { setUnits($0) }) { delete($0) }
        }
        .fullScreenCover(item: $preview) { WeightPhotoPreview(photo: $0) }
        .weightDeleteAlert(id: $deletingID) { delete($0) }
        .weightErrorAlert($errorMessage)
        .sensoryFeedback(.selection, trigger: range)
        .sensoryFeedback(.selection, trigger: unitChanges)
    }

    private func progress(_ series: WeightSeries) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 16) {
                current(series)
                WeightChart(series: series, selectedDate: $selectedDate)
            }
            .padding(.vertical, 8)
        } header: {
            menu("Time range", shown: range.title, selection: $range) {
                ForEach(WeightSeries.Range.allCases, id: \.self) { Text($0.title) }
            }
            .font(.headline)
        }
    }

    /// The latest weight, or the one under the finger.
    private func current(_ series: WeightSeries) -> some View {
        let selected = selectedDate.flatMap(series.nearest)
        let weight = (selected ?? series.latest)?.weight ?? 0
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(NumberFormat.toFixed(weight, 1))
                    .font(.system(size: 40, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText(value: weight))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: weight)
                menu("Weight unit", shown: WeightFormat.unit(units), selection: Binding { units } set: { setUnits($0) }) {
                    ForEach([UnitSystem.metric, .imperial], id: \.self) { Text(WeightFormat.unit($0)) }
                }
                .font(.title3)
            }
            Text(selected.map { "\(WeightFormat.dateLabel($0.day)) · Trend \(NumberFormat.toFixed($0.trend, 1))" } ?? series.summary)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private func menu<Value: Hashable>(_ title: String, shown: String, selection: Binding<Value>, @ViewBuilder options: () -> some View) -> some View {
        Menu {
            Picker(title, selection: selection, content: options)
        } label: {
            HStack(spacing: 4) {
                Text(shown)
                Image(systemName: "chevron.up.chevron.down").font(.footnote)
            }
            .foregroundStyle(Color.secondary)
            .fixedSize()
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .padding(.vertical, -11)
        .accessibilityLabel(title)
        .accessibilityValue(shown)
    }

    private func row(_ entry: WeightEntry, previousKg: Double?) -> some View {
        HStack(spacing: 8) {
            Button { form = .edit(entry) } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(WeightFormat.dateLabel(entry.date))
                        if let note = entry.note { Text(note).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    if let delta = WeightFormat.delta(entry.weightKg, previous: previousKg, units) {
                        Text(delta).font(.subheadline).foregroundStyle(.tertiary)
                    }
                    Text("\(NumberFormat.toFixed(WeightFormat.display(entry.weightKg, units), 1)) \(WeightFormat.unit(units))").foregroundStyle(.secondary)
                }
                .monospacedDigit()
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
        guard newUnits != units else { return }
        units = newUnits
        unitChanges += 1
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
