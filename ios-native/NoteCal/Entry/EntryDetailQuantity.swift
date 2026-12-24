import NoteCalKit
import SwiftUI

/// Has its own keypad, because the system keyboard moves the sheet a second time while it opens.
struct EntryDetailQuantityEditor: View {
    private enum Choice: Hashable {
        case unit(QuantityUnits.QuantityUnit)
        case portion(Int)
        case serving(Int)
    }

    @Environment(\.dismiss) private var dismiss
    let item: FoodItem
    let onSave: (ItemMath.Quantity) -> Void
    @State private var text: String
    @State private var choice: Choice
    /// True until a key is pressed, so that typing replaces the shown amount.
    @State private var isFresh = true
    @State private var taps = 0

    init(item: FoodItem, onSave: @escaping (ItemMath.Quantity) -> Void) {
        (self.item, self.onSave) = (item, onSave)
        let unit = ItemMath.gramsPerServing(item) == nil || (item.servings ?? 1) != 1 ? .servings : QuantityUnits.normalizeUnit(item.unit) ?? .servings
        _choice = State(initialValue: .unit(unit))
        _text = State(initialValue: ItemMath.amountText(of: item, in: unit) ?? "")
    }

    var body: some View {
        EntryDetailPopup("Quantity", initialHeight: 440, confirm: .init(title: "Save", isDisabled: quantity == nil, action: save)) {
            VStack(spacing: 16) {
                amount
                EntryDetailChips(choices: choices, selection: choice, title: title, onSelect: select)
                keypad
            }
        }
        .sensoryFeedback(.selection, trigger: taps)
    }

    private var amount: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(text.isEmpty ? "0" : text).font(.system(size: 44, weight: .bold)).monospacedDigit()
                Text(unitText).font(.title3).foregroundStyle(.secondary)
            }
            Text(caption).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var keypad: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
            ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0"], id: \.self) { key in
                keyButton { press(key) } label: { Text(key) }
            }
            keyButton { delete() } label: { Image(systemName: "delete.left").accessibilityLabel("Delete") }
        }
    }

    private func keyButton(_ action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button {
            action()
            taps += 1
        } label: {
            label().font(.title2.weight(.medium)).frame(maxWidth: .infinity, minHeight: 52).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func press(_ key: String) {
        let old = isFresh || text == "0" && key != "." ? "" : text
        guard old.count < 6, key != "." || !old.contains(".") else { return }
        (text, isFresh) = (key == "." && old.isEmpty ? "0." : old + key, false)
    }

    private func delete() { (text, isFresh) = (String(text.dropLast()), false) }

    private var choices: [Choice] {
        let hasWeight = ItemMath.gramsPerServing(item) != nil
        // Without a known weight, grams cannot be turned into a share of this food.
        let units = (hasWeight ? QuantityUnits.weightUnits : [.servings]).map(Choice.unit)
        if let servings = item.fsServings, !servings.isEmpty {
            return units + servings.indices.filter { (servings[$0].metricAmount ?? 0) > 0 }.map(Choice.serving)
        }
        let portions = item.commonPortions ?? []
        // "100g" says the same as the g unit.
        return units + portions.indices.filter { !hasWeight || portions[$0].label.wholeMatch(of: /\d+ ?g/) == nil }.map(Choice.portion)
    }

    private func label(_ option: Choice) -> String {
        switch option {
        case .unit(.lbs): "lb"
        case .unit(let unit): unit.rawValue
        case .portion(let index): item.commonPortions?[index].label ?? ""
        case .serving(let index): item.fsServings?[index].description ?? ""
        }
    }

    private func title(_ option: Choice) -> String {
        if case .unit(let unit) = option { return unit == .servings ? "Servings" : label(option) }
        let name = label(option).trimmingPrefix("1 ")
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    private var unitText: String {
        if case .unit(let unit) = choice { return unit == .servings && Double(text) == 1 ? "serving" : label(choice) }
        let name = label(choice)
        return name.hasPrefix("1 ") ? String(name.dropFirst(2)) : "× \(name)"
    }

    private var caption: String {
        guard let quantity else { return "Enter an amount" }
        let calories = "\(ItemMath.setting(quantity, in: item).macros.kcal.wholeText) cal"
        guard choice != .unit(.g), let grams else { return calories }
        return "\(calories) · \(grams.wholeText)g"
    }

    private var quantity: ItemMath.Quantity? {
        if case .unit(let unit) = choice { return ItemMath.quantity(from: text, in: unit, of: item) }
        guard let amount = Double(text), amount > 0 else { return nil }
        return switch choice {
        case .unit: nil
        case .portion(let index): item.commonPortions.map { .portions(amount, $0[index]) }
        case .serving(let index): item.fsServings.map { .fatSecret(amount, servingID: $0[index].servingId) }
        }
    }

    /// The chosen amount as a weight. Nil when the weight of this food is not known.
    private var grams: Double? {
        guard let quantity, ItemMath.gramsPerServing(item) != nil else { return nil }
        let edited = ItemMath.setting(quantity, in: item)
        return ItemMath.gramsPerServing(edited).map { $0 * (edited.servings ?? 1) }
    }

    private func select(_ option: Choice) {
        if case .unit(let unit) = option { text = converted(to: unit) ?? text } else { text = "1" }
        (choice, isFresh) = (option, true)
        taps += 1
    }

    private func save() {
        guard let quantity else { return }
        onSave(quantity)
        dismiss()
    }

    private func converted(to unit: QuantityUnits.QuantityUnit) -> String? {
        // The unchanged amount goes through the item, so that saving it changes nothing.
        guard let quantity, ItemMath.setting(quantity, in: item) != item, let grams, let base = ItemMath.gramsPerServing(item) else {
            return ItemMath.amountText(of: item, in: unit)
        }
        return QuantityUnits.formatQtyValue(QuantityUnits.fromGrams(grams, unit) ?? grams / base)
    }
}

#Preview {
    EntryDetailQuantityEditor(
        item: FoodItem(id: "1", entryId: "1", label: "Apple", qty: 182, unit: "g", source: .ai, sourceId: "",
                       macros: Macros(kcal: 95, protein: 0.5, fat: 0.3, carbs: 25), confidence: 0.9,
                       commonPortions: [CommonPortion(label: "1 small", grams: 149), CommonPortion(label: "1 large", grams: 223)])) { _ in }
}
