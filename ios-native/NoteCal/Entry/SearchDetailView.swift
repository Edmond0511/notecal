import NoteCalKit
import SwiftUI

/// Amount and macros of one food, shared by search and the meal builder.
struct SearchDetailView: View {
    private enum Choice: Hashable { case serving(String), portion(Int) }

    @Environment(\.dynamicTypeSize) private var typeSize
    @State var pick: SearchPick
    var buttonTitle = "Add"
    var onAddToMeal: ((SearchPick) -> Void)?
    /// Set when this edits an ingredient of a meal.
    var onRemove: (() -> Void)?
    let onAdd: (SearchPick) -> Void

    @State private var editing: ItemMath.Nutrient?
    @State private var editText = ""
    @State private var showsFacts = false
    @State private var steps = 0
    @FocusState private var isAmountFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                VStack(spacing: 16) {
                    if pick.amount.isScalable {
                        amountRow
                    } else if let serving = pick.servings.first {
                        LabeledContent("Amount", value: serving.description)
                    }
                    if !choices.isEmpty { EntryDetailChips(choices: choices, selection: selection, title: title, onSelect: select) }
                }
                .detailCard()
                HStack {
                    Text("Nutrition").font(.headline)
                    Spacer()
                    Button("See All") { showsFacts = true }.font(.subheadline).buttonStyle(.plain).tapArea(top: 12, leading: 12, bottom: 12, trailing: 12)
                }
                .padding(.horizontal)
                .padding(.top, 12)
                MacroSummary(macros: pick.macros, onEdit: edit).detailCard()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .readableWidth()
        }
        .background(Color(.systemGroupedBackground))
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 0) {
                if !isAmountFocused { SearchAttribution() }
                SearchAddButton(title: buttonTitle) { onAdd(pick) }
            }
        }
        .navigationTitle(pick.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(pick.name).font(.headline).lineLimit(pick.brand == nil ? 2 : 1).minimumScaleFactor(0.8)
                    if let brand = pick.brand { Text(brand).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            if let onAddToMeal {
                ToolbarItem(placement: .primaryAction) { Button("Add to Meal", systemImage: "fork.knife") { onAddToMeal(pick) } }
            }
            if let onRemove {
                ToolbarItem(placement: .primaryAction) { Button("Remove from Meal", systemImage: "trash", action: onRemove) }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isAmountFocused = false }
            }
        }
        .alert(editing?.title ?? "", isPresented: Binding { editing != nil } set: { if !$0 { editing = nil } }, presenting: editing) { nutrient in
            TextField(nutrient.title, text: $editText).keyboardType(.decimalPad)
            Button("Save") {
                if let value = Double(editText.replacingOccurrences(of: ",", with: ".")), value >= 0 { pick.overrides[keyPath: Self.override(nutrient)] = value }
            }
            if pick.overrides[keyPath: Self.override(nutrient)] != nil {
                Button("Revert to calculated") { pick.overrides[keyPath: Self.override(nutrient)] = nil }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showsFacts) { NutritionFactsView(items: [pick.mealItem]) }
        .sensoryFeedback(.selection, trigger: selection)
        .sensoryFeedback(.selection, trigger: pick.amount.unit)
        .sensoryFeedback(.impact(weight: .light), trigger: steps)
    }

    private var amountRow: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text("Amount").frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                stepButton("Less", "minus", up: false)
                HStack(spacing: 4) {
                    TextField("100", text: Binding { pick.amount.text } set: { pick.amount.type($0) })
                        .keyboardType(.decimalPad)
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .fixedSize()
                        .focused($isAmountFocused)
                        .onChange(of: isAmountFocused) { _, isFocused in
                            guard isFocused else { return }
                            Task { UIApplication.shared.sendAction(#selector(UIResponder.selectAll), to: nil, from: nil, for: nil) }
                        }
                        .accessibilityLabel("Amount")
                    unitMenu
                }
                .frame(minWidth: 88)
                stepButton("More", "plus", up: true)
            }
        }
    }

    private func stepButton(_ title: String, _ symbol: String, up: Bool) -> some View {
        GlassIconButton(title, symbol) {
            steps += 1
            pick.amount.step(up: up)
        }
        .buttonRepeatBehavior(.enabled)
    }

    private var unitMenu: some View {
        Menu {
            Picker("Unit", selection: Binding { pick.amount.unit } set: { pick.amount.convert(to: $0) }) {
                ForEach(EntryBuilders.Amount.units, id: \.self) { Text($0.rawValue) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(pick.amount.unit.rawValue)
                Image(systemName: "chevron.up.chevron.down").font(.footnote)
            }
            .foregroundStyle(.secondary)
            .fixedSize()
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("Unit, \(pick.amount.unit.rawValue)")
    }

    private var choices: [Choice] {
        pick.servings.filter { ($0.metricAmount ?? 0) > 0 }.map { .serving($0.servingId) } + pick.portions.indices.map(Choice.portion)
    }

    private var selection: Choice? {
        if let id = pick.amount.servingId { return .serving(id) }
        return pick.portions.firstIndex { $0.grams == pick.amount.customGrams }.map(Choice.portion)
    }

    private func title(_ choice: Choice) -> String {
        switch choice {
        case .serving(let id): pick.servings.first { $0.servingId == id }?.description ?? ""
        case .portion(let index): pick.portions[index].label
        }
    }

    private func select(_ choice: Choice) {
        switch choice {
        case .serving(let id): if let serving = pick.servings.first(where: { $0.servingId == id }) { pick.amount.select(serving) }
        case .portion(let index): pick.amount.select(grams: pick.portions[index].grams)
        }
    }

    private func edit(_ nutrient: ItemMath.Nutrient) {
        editText = NumberFormat.jsString(NumberFormat.jsRound(nutrient.value(in: pick.macros) ?? 0))
        editing = nutrient
    }

    private static func override(_ nutrient: ItemMath.Nutrient) -> WritableKeyPath<EntryBuilders.MacroOverrides, Double?> {
        switch nutrient {
        case .protein: \.protein
        case .carbs: \.carbs
        case .fat: \.fat
        default: \.kcal
        }
    }
}

struct SearchAddButton: View {
    let title: String
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
        } label: { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .padding()
            .sensoryFeedback(.impact(weight: .medium), trigger: taps)
    }
}

struct SearchAttribution: View {
    var body: some View {
        Text("[Powered by fatsecret Platform API](https://platform.fatsecret.com)").font(.caption).tint(.secondary).frame(maxWidth: .infinity)
    }
}

#Preview {
    let serving = FatSecretServing(servingId: "1", description: "1 bar", metricAmount: 45, metricUnit: "g",
                                   macros: Macros(kcal: 190, protein: 10.5, fat: 7.2, carbs: 21))
    return SearchDetailView(pick: SearchPick(BarcodeProduct(barcode: "0123", foodId: "1", name: "Protein Bar", brand: "ACME", servings: [serving]))) { _ in }
}
