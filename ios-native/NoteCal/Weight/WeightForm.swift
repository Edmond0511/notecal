import AVFoundation
import NoteCalKit
import PhotosUI
import SwiftUI

/// Logs a weight, or edits `entry`.
struct WeightForm: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let entry: WeightEntry?
    let units: UnitSystem
    let onDelete: (String) -> Void
    private let initialWeight: String

    @State private var weight: String
    @State private var date: Date
    @State private var note: String
    @State private var photos: [WeightPhoto]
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
    @FocusState private var isWeightFocused: Bool

    init(entry: WeightEntry?, units: UnitSystem, onDelete: @escaping (String) -> Void) {
        (self.entry, self.units, self.onDelete) = (entry, units, onDelete)
        initialWeight = entry.map { WeightFormat.text($0.weightKg, units) } ?? ""
        _weight = State(initialValue: initialWeight)
        _date = State(initialValue: entry.flatMap { DayKeys.date(from: $0.date) } ?? .now)
        _note = State(initialValue: entry?.note ?? "")
        _photos = State(initialValue: entry?.photoReferences.map(WeightPhoto.stored) ?? [])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        TextField("0.0", text: $weight)
                            .font(.system(size: 48, weight: .semibold, design: .rounded))
                            .multilineTextAlignment(.center)
                            .keyboardType(.decimalPad)
                            .focused($isWeightFocused)
                            .onChange(of: weight) { _, text in weight = WeightFormat.cleanInput(text) }
                        Text(WeightFormat.unit(units)).font(.title3).foregroundStyle(.secondary)
                    }
                    .listRowSeparator(.hidden)
                    Button {
                        isWeightFocused = false
                        withAnimation { showsCalendar.toggle() }
                    } label: {
                        LabeledContent("Date", value: WeightFormat.dateLabel(DayKeys.key(for: date)))
                    }
                    .tint(.primary)
                    if showsCalendar { DatePicker("Date", selection: $date, displayedComponents: .date).datePickerStyle(.graphical) }
                }
                Section("Note") { TextField("Optional", text: $note, axis: .vertical) }
                Section("Progress Photos") { photoStrip }
            }
            .navigationTitle(entry == nil ? "Log Weight" : "Edit Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if let entry {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Delete", systemImage: "trash", role: .destructive) { deletingID = entry.id }.tint(.red)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) { Label("Save Entry", systemImage: "checkmark").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(weight.isEmpty || isSaving)
                    .padding()
                    .background(.bar)
            }
        }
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
    }

    private var photoStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(photos) { photo in
                    Button { preview = photo } label: {
                        WeightPhotoImage(photo: photo).frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 12))
                    }
                    .accessibilityLabel("Progress Photos")
                    .overlay(alignment: .topTrailing) {
                        Button("Remove", systemImage: "xmark.circle.fill") { photos.removeAll { $0.id == photo.id } }
                            .labelStyle(.iconOnly)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .red)
                            .padding(4)
                            .contentShape(.rect)
                    }
                }
                Button { showsPhotoOptions = true } label: {
                    Image(systemName: "camera").frame(width: 72, height: 72).background(.quaternary, in: .rect(cornerRadius: 12))
                }
                .accessibilityLabel("Add Photo")
            }
            .buttonStyle(.plain)
        }
    }

    private func save() {
        // The shown weight is rounded, so an untouched one keeps its stored value.
        let unchangedKg = weight == initialWeight ? entry?.weightKg : nil
        guard let kg = unchangedKg ?? WeightFormat.kg(from: weight, units) else { return haptic(.error) }
        guard let store = WeightStore(session: session) else { return }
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
                haptic(.success)
                dismiss()
            } catch {
                haptic(.error)
                errorMessage = error.localizedDescription
            }
        }
    }

    private func haptic(_ type: UINotificationFeedbackGenerator.FeedbackType) { UINotificationFeedbackGenerator().notificationOccurred(type) }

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
