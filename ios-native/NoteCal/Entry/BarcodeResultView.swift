import NoteCalKit
import SwiftData
import SwiftUI

/// The product that was scanned, or a text field when there is none.
struct BarcodeResultView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.addMealIngredient) private var addMealIngredient
    let phase: BarcodeSheet.Phase
    let date: DayKey
    let onScanAgain: () -> Void
    let onFinish: () -> Void
    @State private var text = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            switch phase {
            case .scanning, .loading: ProgressView("Looking up product...").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .found(let pick): SearchDetailView(pick: pick, onAdd: add)
            case .notFound:
                manualEntry("Product not found", "This barcode isn't in our database. Type the product name below and we'll calculate the macros for you.")
            case .failed(let message): manualEntry(message, "Type the product name below and we'll calculate the macros for you.")
            }
        }
        .disabled(isSaving)
        .searchErrorAlert($errorMessage)
    }

    private var foodText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func manualEntry(_ title: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title3.weight(.semibold))
            // The AI looks up lines of the note, not ingredients.
            if addMealIngredient == nil {
                Text(message).foregroundStyle(.secondary)
                HStack {
                    TextField("Search", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.go)
                        .focused($isFocused)
                        .onSubmit(addText)
                    Button("Add", systemImage: "arrow.right", action: addText)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderedProminent)
                        .disabled(foodText.isEmpty)
                }
            }
            Button("Scan Again", systemImage: "barcode.viewfinder", action: onScanAgain).frame(maxWidth: .infinity)
            Spacer()
        }
        .padding(24)
        .onAppear { isFocused = true }
    }

    private func add(_ pick: SearchPick) {
        guard let addMealIngredient else { return save { try await session.log([pick], on: date) } }
        addMealIngredient(pick.mealItem)
        onFinish()
    }

    private func addText() {
        let food = foodText
        guard !food.isEmpty else { return }
        save { try await session.logText(food, on: date) }
    }

    private func save(_ work: @escaping () async throws -> Void) {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await work()
                onFinish()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}

private extension AppSession {
    /// Adds a line to the note, which the AI then looks up.
    func logText(_ text: String, on date: DayKey) async throws {
        guard let store = EntryStore(session: self), let context = container?.mainContext,
              let mode = try SettingsStore(session: self)?.current().entryMode else { return }
        let line = mode == .freeform ? text : "\(EntryParsing.emDash) \(text)"
        let content = try context.fetch(FetchDescriptor<DocumentRecord>(predicate: #Predicate { $0.date == date })).first?.content ?? ""
        try await store.applyDocument(date: date, content: content.isEmpty ? line : "\(content)\n\(line)")
    }
}

extension View {
    func searchErrorAlert(_ message: Binding<String?>) -> some View {
        alert("Something went wrong", isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }) {
            Button("OK", role: .cancel) {}
        } message: { Text(message.wrappedValue ?? "") }
    }
}
