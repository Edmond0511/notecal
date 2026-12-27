import NoteCalKit
import SwiftUI

/// Floats over a food list while foods are picked: the total, the picks when opened, and the Add button.
struct PickTray<ID: Hashable>: View {
    struct Item: Identifiable {
        let id: ID, name: String, kcal: Double
    }

    @Environment(\.isEnabled) private var isEnabled
    let items: [Item]
    var onOpen: ((ID) -> Void)?
    let onRemove: (ID) -> Void
    let onAdd: () -> Void
    @State private var isExpanded = false
    @State private var taps = 0
    @ScaledMetric private var rowHeight = 48.0

    var body: some View {
        VStack(spacing: 0) {
            header
            if isExpanded { picks }
            Button {
                taps += 1
                onAdd()
            } label: { (isEnabled ? addLabel.foregroundStyle(Color.onAccent) : addLabel).frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        // Larger text would cut off the total.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .padding(.horizontal)
        .padding(.bottom, 8)
        .readableWidth()
        .animation(.easeInOut(duration: 0.25), value: items.map(\.id))
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
        .sensoryFeedback(.selection, trigger: isExpanded)
    }

    private var addLabel: Text { Text("Add").fontWeight(.semibold) }

    private var header: some View {
        let kcal = items.reduce(0) { $0 + $1.kcal }
        let count = "\(items.count) \(items.count == 1 ? "food" : "foods")"
        return Button {
            UIApplication.shared.endEditing()
            withAnimation(.easeInOut(duration: 0.25)) { isExpanded.toggle() }
        } label: {
            HStack(spacing: 8) {
                Text(count).contentTransition(.numericText(value: Double(items.count)))
                Spacer()
                HStack(spacing: 4) {
                    NutrientIcon(.kcal, size: 18)
                    Text("\(text(kcal)) cal").monospacedDigit().contentTransition(.numericText(value: kcal))
                }
                Image(systemName: "chevron.up")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .font(.headline)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count), \(text(kcal)) calories")
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
    }

    private var picks: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    HStack(spacing: 8) {
                        name(of: item)
                        Text("\(text(item.kcal)) cal").foregroundStyle(.secondary).monospacedDigit()
                        Button("Remove \(item.name)", systemImage: "minus") { onRemove(item.id) }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                            .padding(.trailing, -12)
                    }
                    .font(.subheadline)
                    .frame(height: rowHeight)
                }
            }
            .padding(.horizontal, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: rowHeight * min(Double(items.count), 4.5))
        .padding(.bottom, 8)
        .buttonStyle(.plain)
        .transition(.opacity)
    }

    @ViewBuilder private func name(of item: Item) -> some View {
        let name = Text(item.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        if let onOpen {
            Button { onOpen(item.id) } label: { name.frame(minHeight: 44).contentShape(.rect) }
        } else {
            name
        }
    }

    private func text(_ value: Double) -> String { NumberFormat.truncateNumber(value) }
}

/// The plus of a food row, which becomes a check once the food is picked.
struct PickMark: View {
    var isPicked = false

    var body: some View {
        Image(systemName: isPicked ? "checkmark.circle.fill" : "plus")
            .font(isPicked ? .title2 : .title3.weight(.medium))
            .foregroundStyle(isPicked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 30, height: 30)
            .contentShape(Rectangle().inset(by: -7))
    }
}

extension View {
    /// Shows `tray` at the bottom while something is picked.
    func pickTray(isShown: Bool, @ViewBuilder tray: () -> some View) -> some View {
        let tray = tray()
        return safeAreaBar(edge: .bottom) {
            VStack { if isShown { tray.transition(.move(edge: .bottom).combined(with: .opacity)) } }
                .animation(.easeInOut(duration: 0.25), value: isShown)
        }
    }
}

extension UIApplication {
    /// Closes the keyboard and keeps the search, which clearing the focus of a search field would cancel.
    func endEditing() { sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

#Preview {
    @Previewable @State var items = [("Chicken Burrito Bowl", 830.0), ("Scrambled Eggs and Toast", 263)].map { PickTray<String>.Item(id: $0.0, name: $0.0, kcal: $0.1) }
    PickTray(items: items) { id in items.removeAll { $0.id == id } } onAdd: {}
}
