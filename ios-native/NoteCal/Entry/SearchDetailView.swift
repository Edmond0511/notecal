import Charts
import NoteCalKit
import SwiftUI

/// Amount and macros of one food, shared by search and the barcode scanner.
struct SearchDetailView: View {
    private typealias Nutrient = (label: String, value: WritableKeyPath<EntryBuilders.MacroOverrides, Double?>)

    @State var pick: SearchPick
    var buttonTitle = "Add"
    var onAddToMeal: ((SearchPick) -> Void)?
    /// Set when this edits an ingredient of a meal.
    var onRemove: (() -> Void)?
    let onAdd: (SearchPick) -> Void

    @State private var editing: Nutrient?
    @State private var editText = ""
    @State private var showsFacts = false
    @FocusState private var isAmountFocused: Bool

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    if let brand = pick.brand { Text(brand).font(.subheadline).foregroundStyle(.secondary) }
                    Text(pick.name).font(.title3.weight(.semibold))
                }
                servingPills
                if pick.amount.isScalable { amountRow }
            }
            Section {
                nutrition
            } header: {
                HStack {
                    Text("Nutrition")
                    Spacer()
                    Button("See All") { showsFacts = true }.font(.subheadline).textCase(nil)
                }
            }
            if let onAddToMeal { Button("Add to meal", systemImage: "fork.knife") { onAddToMeal(pick) } }
            if let onRemove {
                Button("Remove from Meal", systemImage: "trash", role: .destructive, action: onRemove).foregroundStyle(.red)
            }
            Section {} footer: { SearchAttribution() }
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .bottom) { SearchAddButton(title: buttonTitle) { onAdd(pick) } }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isAmountFocused = false }
            }
        }
        .alert(editing?.label ?? "", isPresented: Binding { editing != nil } set: { if !$0 { editing = nil } }, presenting: editing) { nutrient in
            TextField(nutrient.label, text: $editText).keyboardType(.decimalPad)
            Button("Save") {
                if let value = Double(editText.replacingOccurrences(of: ",", with: ".")), value >= 0 { pick.overrides[keyPath: nutrient.value] = value }
            }
            if pick.overrides[keyPath: nutrient.value] != nil {
                Button("Revert to calculated") { pick.overrides[keyPath: nutrient.value] = nil }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showsFacts) { NutritionFactsView(items: [pick.mealItem]) }
        .sensoryFeedback(.impact(weight: .light), trigger: pick.amount.servingId)
    }

    @ViewBuilder private var servingPills: some View {
        let servings = pick.servings.filter { ($0.metricAmount ?? 0) > 0 }
        if !servings.isEmpty || !pick.portions.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(servings, id: \.servingId) { serving in
                        pill(serving.description, grams: serving.metricAmount ?? 0, isSelected: serving.servingId == pick.amount.servingId) {
                            pick.amount.select(serving)
                        }
                    }
                    ForEach(Array(pick.portions.enumerated()), id: \.offset) { _, portion in
                        pill(portion.label, grams: portion.grams, isSelected: portion.grams == pick.amount.customGrams) {
                            pick.amount.select(grams: portion.grams)
                        }
                    }
                }
            }
        } else if let serving = pick.servings.first {
            LabeledContent("Serving", value: serving.description)
        }
    }

    private func pill(_ title: String, grams: Double, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack {
                Text(title).font(.subheadline.weight(.medium))
                Text("\(NumberFormat.jsString(NumberFormat.jsRound(grams)))g").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(Color(.secondarySystemBackground)), in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var amountRow: some View {
        HStack {
            Text("Serving")
            Spacer()
            TextField("100", text: Binding { pick.amount.text } set: { pick.amount.type($0) })
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($isAmountFocused)
                .onChange(of: isAmountFocused) { _, isFocused in
                    guard isFocused else { return }
                    Task { UIApplication.shared.sendAction(#selector(UIResponder.selectAll), to: nil, from: nil, for: nil) }
                }
                .accessibilityLabel("Serving")
            Text(pick.amount.unit.rawValue).foregroundStyle(.secondary)
            Stepper("Serving") { pick.amount.step(up: true) } onDecrement: { pick.amount.step(up: false) }.labelsHidden()
        }
        Picker("Unit", selection: Binding { pick.amount.unit } set: { pick.amount.convert(to: $0) }) {
            ForEach(EntryBuilders.Amount.units, id: \.self) { Text($0.rawValue) }
        }
        .pickerStyle(.segmented)
    }

    private var nutrition: some View {
        let macros = pick.macros
        let rows: [(name: String, grams: Double, kcal: Double, color: Color, value: WritableKeyPath<EntryBuilders.MacroOverrides, Double?>)] = [
            ("Protein", macros.protein, macros.protein * 4, ItemMath.Nutrient.protein.color, \.protein),
            ("Carbs", macros.carbs, macros.carbs * 4, ItemMath.Nutrient.carbs.color, \.carbs),
            ("Fat", macros.fat, macros.fat * 9, ItemMath.Nutrient.fat.color, \.fat),
        ]
        return HStack(spacing: 24) {
            Button { edit("Calories", macros.kcal, \.kcal) } label: {
                Chart(rows, id: \.name) { row in
                    SectorMark(angle: .value(row.name, row.kcal), innerRadius: .ratio(0.84), angularInset: 1).foregroundStyle(row.color)
                }
                .background { Circle().strokeBorder(.quaternary, lineWidth: 7) }
                .overlay {
                    VStack {
                        Text(NumberFormat.truncateNumber(macros.kcal)).font(.title3.weight(.semibold)).contentTransition(.numericText())
                        Text("cal").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 92, height: 92)
            }
            .accessibilityLabel("Calories, \(NumberFormat.truncateNumber(macros.kcal))")
            VStack(spacing: 12) {
                ForEach(rows, id: \.name) { row in
                    Button { edit(row.name, row.grams, row.value) } label: {
                        HStack {
                            Circle().fill(row.color).frame(width: 8, height: 8)
                            Text(row.name)
                            Spacer()
                            Text("\(NumberFormat.truncateNumber(row.grams))g").monospacedDigit()
                        }
                        .contentShape(.rect)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .animation(.default, value: macros)
    }

    private func edit(_ label: String, _ value: Double, _ path: WritableKeyPath<EntryBuilders.MacroOverrides, Double?>) {
        editText = NumberFormat.jsString(NumberFormat.jsRound(value))
        editing = (label, path)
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
        Text("[Powered by fatsecret Platform API](https://platform.fatsecret.com)").font(.caption).frame(maxWidth: .infinity)
    }
}

#Preview {
    let serving = FatSecretServing(servingId: "1", description: "1 bar", metricAmount: 45, metricUnit: "g",
                                   macros: Macros(kcal: 190, protein: 10.5, fat: 7.2, carbs: 21))
    return SearchDetailView(pick: SearchPick(BarcodeProduct(barcode: "0123", foodId: "1", name: "Protein Bar", brand: "ACME", servings: [serving]))) { _ in }
}
