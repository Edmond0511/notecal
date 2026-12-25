import AVFoundation
import NoteCalKit
import PhotosUI
import SwiftUI

/// Logs a weight, or edits `entry`.
struct WeightForm: View {
    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let entry: WeightEntry?
    let history: [WeightEntry]
    @Binding var units: UnitSystem
    let onDelete: (String) -> Void

    @State private var weight: String
    /// The weight behind the rounded text, until the text is changed by hand.
    @State private var exactKg: Double?
    @State private var isFresh = true
    @State private var date: Date
    @State private var note: String
    @State private var photos: [WeightPhoto]
    @State private var showsKeypad = false
    @State private var showsCalendar = false
    @State private var showsPhotoOptions = false
    @State private var showsCamera = false
    @State private var showsCameraDenied = false
    @State private var showsLibrary = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var preview: WeightPhoto?
    @State private var deletingID: String?
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var saved = false
    @State private var saveFailures = 0

    /// `history` is sorted newest first. A new weight starts at the latest one, or at `profileKg` when there is none.
    init(entry: WeightEntry?, history: [WeightEntry], profileKg: Double?, units: Binding<UnitSystem>, onDelete: @escaping (String) -> Void) {
        (self.entry, self.history, self.onDelete) = (entry, history, onDelete)
        _units = units
        let kg = entry?.weightKg ?? history.first?.weightKg ?? profileKg ?? 70
        _exactKg = State(initialValue: kg)
        _weight = State(initialValue: Self.text(kg, units.wrappedValue))
        _date = State(initialValue: entry.flatMap { DayKeys.date(from: $0.date) } ?? .now)
        _note = State(initialValue: entry?.note ?? "")
        _photos = State(initialValue: entry?.photoReferences.map(WeightPhoto.stored) ?? [])
    }

    var body: some View {
        LogSheet(entry == nil ? "Log Weight" : "Edit Entry", actionTitle: entry == nil ? "Log Weight" : "Save", isDisabled: kg == nil || isSaving, action: save) {
            weightCard
            if showsKeypad {
                AmountKeypad(text: typedWeight, isFresh: $isFresh, rowHeight: 46)
                    .padding(.horizontal)
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
                    .transition(.opacity)
            } else {
                details.transition(.opacity)
            }
        } trailing: {
            if let entry { GlassIconButton("Delete", "trash") { deletingID = entry.id }.foregroundStyle(.red) }
        }
        .onChange(of: units) { old, new in convert(from: old, to: new) }
        .confirmationDialog("Add Photo", isPresented: $showsPhotoOptions, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Take Photo") { openCamera() } }
            Button("Choose from Library") { showsLibrary = true }
        }
        .photosPicker(isPresented: $showsLibrary, selection: $pickedItem, matching: .images)
        .onChange(of: pickedItem) { _, item in if let item { addLibraryPhoto(item) } }
        .fullScreenCover(isPresented: $showsCamera) { CameraPicker { image in Task { await addPhoto(image) } }.ignoresSafeArea() }
        .fullScreenCover(item: $preview) { WeightPhotoPreview(photo: $0) }
        .alert("Camera access disabled", isPresented: $showsCameraDenied) {
            Button("Cancel", role: .cancel) {}
            Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
        } message: { Text("Enable camera access in Settings to take a progress photo.") }
        .weightDeleteAlert(id: $deletingID) {
            onDelete($0)
            dismiss()
        }
        .weightErrorAlert($errorMessage)
        .sensoryFeedback(.selection, trigger: units)
        .sensoryFeedback(.impact(weight: .light), trigger: showsKeypad)
        .sensoryFeedback(.success, trigger: saved)
        .sensoryFeedback(.error, trigger: saveFailures)
    }

    private var weightCard: some View {
        VStack(spacing: 16) {
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Button { toggle($showsKeypad) } label: {
                        Text(weight.isEmpty ? "0" : weight)
                            .font(.system(size: 48, weight: .bold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Weight")
                    .accessibilityValue("\(weight) \(WeightFormat.unit(units))")
                    .accessibilityHint(showsKeypad ? "Hides the keypad" : "Shows a keypad")
                    Menu {
                        Picker("Weight unit", selection: $units) {
                            ForEach([UnitSystem.metric, .imperial], id: \.self) { Text(WeightFormat.unit($0)) }
                        }
                    } label: { UnitMenuLabel(unit: WeightFormat.unit(units)) }
                        .padding(.vertical, -11)
                        .accessibilityLabel("Weight unit")
                        .accessibilityValue(WeightFormat.unit(units))
                }
                Text(comparison).font(.subheadline).multilineTextAlignment(.center).monospacedDigit().foregroundStyle(.secondary)
            }
            RulerPicker(label: "Weight", value: tenths, ruler: ruler, valueText: "\(weight) \(WeightFormat.unit(units))", tilt: .constant(0))
                .frame(height: 64)
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2),
                                           .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                }
                .padding(.horizontal, -16)
        }
        .detailCard()
    }

    private var details: some View {
        VStack(spacing: 0) {
            Button { toggle($showsCalendar) } label: {
                row("Date") { Text(WeightFormat.dateLabel(DayKeys.key(for: date))).foregroundStyle(.secondary) }
            }
            .buttonStyle(.plain)
            if showsCalendar {
                DatePicker("Date", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(.horizontal)
                    .onChange(of: date) { toggle($showsCalendar) }
            } else {
                Divider().padding(.leading)
                row("Note") {
                    TextField("Add", text: $note, axis: .vertical).multilineTextAlignment(.trailing).foregroundStyle(.secondary).lineLimit(1...4)
                }
                Divider().padding(.leading)
                row("Photos") { photoStrip }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }

    private func row(_ title: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 16) {
            Text(title)
            value().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(.rect)
    }

    private var photoStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(photos) { photo in
                    Menu {
                        Button("View Photo", systemImage: "photo") { preview = photo }
                        Button("Remove Photo", systemImage: "trash", role: .destructive) { photos.removeAll { $0.id == photo.id } }
                    } label: {
                        WeightPhotoImage(photo: photo).frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 12))
                    }
                    .accessibilityLabel("Progress Photo")
                }
                Button { showsPhotoOptions = true } label: {
                    Image(systemName: "camera").dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(width: 44, height: 44).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                }
                .accessibilityLabel("Add Photo")
            }
            .buttonStyle(.plain)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .defaultScrollAnchor(.trailing)
    }

    private static func text(_ kg: Double, _ units: UnitSystem) -> String { NumberFormat.toFixed(WeightFormat.display(kg, units), 1) }

    private var kg: Double? { exactKg ?? WeightFormat.kg(from: weight, units) }

    /// The latest other weight up to the chosen day.
    private var comparison: String {
        guard let kg else { return "Enter a weight" }
        let day = DayKeys.key(for: date)
        return WeightFormat.comparison(kg, to: history.first { $0.date <= day && $0.id != entry?.id }, units)
    }

    private var ruler: SetupRuler {
        let range = units == .imperial ? 400...7000 : 200...3200
        return SetupRuler(range: min(range.lowerBound, shownTenths)...max(range.upperBound, shownTenths), spacing: 11, majorEvery: 10)
    }

    private var shownTenths: Int { Int(NumberFormat.jsRound((Double(weight) ?? 0) * 10)) }

    private var tenths: Binding<Int> {
        Binding { shownTenths } set: { value in
            (weight, exactKg, isFresh) = (NumberFormat.toFixed(Double(value) / 10, 1), nil, true)
        }
    }

    private var typedWeight: Binding<String> {
        Binding { weight } set: { (weight, exactKg) = ($0, nil) }
    }

    private func toggle(_ flag: Binding<Bool>) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { flag.wrappedValue.toggle() }
    }

    private func convert(from old: UnitSystem, to new: UnitSystem) {
        guard let kg = exactKg ?? WeightFormat.kg(from: weight, old) else { return }
        (exactKg, weight, isFresh) = (kg, Self.text(kg, new), true)
    }

    private func save() {
        guard let kg, let store = WeightStore(session: session) else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            let (day, newPhotos) = (DayKeys.key(for: date), photos.compactMap(\.newJPEG))
            do {
                if let entry {
                    let removed = Set(entry.photoReferences).subtracting(photos.compactMap(\.reference))
                    try await store.update(entry, date: day, weightKg: kg, note: note, removedPhotos: removed, newPhotos: newPhotos)
                } else {
                    try await store.add(date: day, weightKg: kg, note: note, photos: newPhotos)
                }
                saved = true
                dismiss()
            } catch {
                saveFailures += 1
                errorMessage = error.localizedDescription
            }
        }
    }

    private func openCamera() {
        Task { if await AVCaptureDevice.requestAccess(for: .video) { showsCamera = true } else { showsCameraDenied = true } }
    }

    private func addLibraryPhoto(_ item: PhotosPickerItem) {
        pickedItem = nil
        Task {
            do { await addPhoto(try await item.loadTransferable(type: Data.self).flatMap(UIImage.init)) } catch { errorMessage = error.localizedDescription }
        }
    }

    private func addPhoto(_ image: UIImage?) async {
        guard let image, let jpeg = await WeightPhoto.squareJPEG(image) else { return errorMessage = "This photo could not be read." }
        photos.append(.new(UUID(), jpeg))
    }
}
