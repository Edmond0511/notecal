import NoteCalKit
import SwiftData
import SwiftUI

/// The product that was scanned, or a text field when there is none. Floats over the camera.
struct BarcodeResultPanel: View {
    @Environment(AppSession.self) private var session
    @Environment(\.addMealIngredient) private var addMealIngredient
    let phase: BarcodeSheet.Phase
    let date: DayKey
    let onScanAgain: () -> Void
    let onClose: () -> Void
    let onFinish: () -> Void
    @State private var text = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .glassEffect(.regular.tint(.white.opacity(0.7)), in: .rect(cornerRadius: 40))
        .disabled(isSaving)
        .searchErrorAlert($errorMessage)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var content: some View {
        Group {
            switch phase {
            case .scanning, .loading: BarcodeSkeletonCard(onClose: onClose)
            case .found(let pick): BarcodeProductView(pick: pick, onClose: onClose, onAdd: add)
            case .notFound: manualEntry("Product not found")
            case .failed(let message): manualEntry(message)
            }
        }
        .padding(20)
    }

    private var foodText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func manualEntry(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Text(title).font(.title2.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                    PanelCloseButton(action: onClose)
                }
                // The AI looks up lines of the note, not ingredients.
                if addMealIngredient == nil {
                    Text("Type its name and we'll calculate the calories and macros for you.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if addMealIngredient == nil {
                HStack(spacing: 8) {
                    TextField("Product name", text: $text)
                        .submitLabel(.go)
                        .onSubmit(addText)
                        .padding(.horizontal)
                        .frame(minHeight: 50)
                        .background(.quaternary.opacity(0.5), in: .capsule)
                    Button("Add", systemImage: "arrow.up", action: addText)
                        .labelStyle(.iconOnly)
                        .font(.headline)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(foodText.isEmpty ? .tertiary : .primary)
                        .frame(width: 50, height: 50)
                        .background(.quaternary.opacity(0.5), in: .circle)
                        .buttonStyle(.plain)
                        .disabled(foodText.isEmpty)
                }
            }
            Button(action: onScanAgain) { Text("Scan Again").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
        }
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

private struct PanelCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button("Close", systemImage: "xmark", action: action)
            .labelStyle(.iconOnly)
            .font(.subheadline.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(.secondary)
            .frame(width: 32, height: 32)
            .background(.quaternary.opacity(0.5), in: .circle)
            .tapArea(top: 8, leading: 8, bottom: 8, trailing: 8)
            .buttonStyle(.plain)
    }
}

/// About as tall as the product, so the panel hardly moves when it arrives.
private struct BarcodeSkeletonCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                Capsule().frame(width: 180, height: 24)
                Capsule().frame(width: 110, height: 16)
            }
            .frame(height: 88, alignment: .top)
            RoundedRectangle(cornerRadius: 20).frame(height: 58)
            Capsule().frame(height: 50)
        }
        .foregroundStyle(.quaternary)
        .shimmering(reduceMotion ? nil : 1.6)
        .accessibilityElement()
        .accessibilityLabel("Looking up product")
        .overlay(alignment: .topTrailing) { PanelCloseButton(action: onClose) }
    }
}

/// The amount and nutrition of a scanned product.
private struct BarcodeProductView: View {
    private enum Editor: Identifiable {
        case quantity, facts, nutrient(ItemMath.Nutrient)

        var id: String {
            switch self {
            case .quantity: "quantity"
            case .facts: "facts"
            case .nutrient(let nutrient): nutrient.rawValue
            }
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @State var pick: SearchPick
    let onClose: () -> Void
    let onAdd: (SearchPick) -> Void
    @State private var editor: Editor?
    @State private var adds = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let brand = pick.brand { Text(brand).font(.subheadline).foregroundStyle(.secondary) }
                        Text(pick.name).font(.title2.weight(.semibold)).lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    PanelCloseButton(action: onClose)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        amount
                        Spacer(minLength: 0)
                        seeAll
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        amount
                        seeAll
                    }
                }
            }
            nutrients
            Button {
                adds += 1
                onAdd(pick)
            } label: { Text("Add").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
        }
        .buttonStyle(.plain)
        .sheet(item: $editor, content: editorSheet)
        .sensoryFeedback(.impact(weight: .medium), trigger: adds)
    }

    private var seeAll: some View {
        Button("See All") { editor = .facts }.font(.subheadline).foregroundStyle(.secondary).tapArea(top: 12, leading: 12, bottom: 12, trailing: 8)
    }

    @ViewBuilder private var amount: some View {
        if pick.canEditQuantity {
            Button { editor = .quantity } label: {
                HStack(spacing: 4) {
                    Text(pick.amountText)
                    Image(systemName: "pencil").imageScale(.small).foregroundStyle(.secondary)
                }
                .amountPill()
                .tapArea(top: 6, bottom: 6)
            }
            .accessibilityLabel("Edit Quantity, \(pick.amountText)")
        } else {
            Text(pick.amountText).amountPill()
        }
    }

    private var nutrients: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 12) {
            ForEach([ItemMath.Nutrient.kcal, .protein, .fat, .carbs], id: \.self) { nutrient in
                let value = nutrient.value(in: pick.macros) ?? 0
                Button { editor = .nutrient(nutrient) } label: {
                    VStack(spacing: 2) {
                        NutrientIcon(nutrient, size: 18)
                        Text(value.wholeText + (nutrient == .kcal ? "" : nutrient.unit)).font(.headline).monospacedDigit()
                            .contentTransition(.numericText(value: value))
                            .animation(.easeOut(duration: 0.3), value: value)
                        Text(nutrient.title).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .accessibilityLabel("Edit \(nutrient.title), \(value.wholeText) \(nutrient.unit)")
            }
        }
    }

    @ViewBuilder private func editorSheet(_ editor: Editor) -> some View {
        switch editor {
        case .quantity: EntryDetailQuantityEditor(item: pick.calculatedItem) { pick.setQuantity($0) }
        case .facts: NutritionFactsView(items: [pick.mealItem])
        case .nutrient(let nutrient):
            EntryDetailNutrientEditor(nutrient: nutrient, current: nutrient.value(in: pick.macros) ?? 0,
                                      original: nutrient.value(in: pick.calculatedItem.macros)) { value in
                pick.setOverride(value, for: nutrient)
            } onRevert: { pick.setOverride(nil, for: nutrient) }
        }
    }
}

private extension View {
    func amountPill() -> some View {
        font(.subheadline.weight(.medium)).monospacedDigit().lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.quaternary.opacity(0.5), in: .capsule)
    }
}

private extension AppSession {
    /// Adds a line to the note, which the AI then looks up.
    func logText(_ text: String, on date: DayKey) async throws {
        guard let store = EntryStore(session: self), let context = container?.mainContext else { return }
        let content = try context.fetch(FetchDescriptor<DocumentRecord>(predicate: #Predicate { $0.date == date })).first?.content ?? ""
        try await store.applyDocument(date: date, content: content.isEmpty ? text : "\(content)\n\(text)")
    }
}

extension View {
    func searchErrorAlert(_ message: Binding<String?>) -> some View {
        alert("Something went wrong", isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }) {
            Button("OK", role: .cancel) {}
        } message: { Text(message.wrappedValue ?? "") }
    }
}
