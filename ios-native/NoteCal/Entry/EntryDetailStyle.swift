import NoteCalKit
import SwiftUI

extension View {
    func detailPill(_ fill: some ShapeStyle = .quaternary.opacity(0.5)) -> some View {
        font(.caption.weight(.medium)).monospacedDigit().lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(fill, in: .capsule)
    }

    /// The radius matches native `List` sections.
    func detailCard() -> some View {
        padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(.rect(cornerRadius: 26))
    }

    /// Solid in dark, where the page behind shows through the glass of a short sheet.
    func popupBackground() -> some View { modifier(PopupBackground()) }

    /// Grows the tap target without moving anything.
    func tapArea(top: CGFloat, leading: CGFloat = 0, bottom: CGFloat, trailing: CGFloat = 0) -> some View {
        padding(EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: trailing))
            .contentShape(.rect)
            .padding(EdgeInsets(top: -top, leading: -leading, bottom: -bottom, trailing: -trailing))
    }

    /// Fades scrolled content into the page color under the title and at the bottom edge.
    func detailPage() -> some View {
        let page = Color(.systemGroupedBackground), clear = page.opacity(0)
        return contentMargins(.bottom, 48, for: .scrollContent)
            .scrollEdgeEffectHidden(true, for: .all)
            .overlay {
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: page, location: 0.5), .init(color: clear, location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 84)
                    Spacer(minLength: 0)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) {
                Color.clear.frame(height: 48)
                    .background { LinearGradient(colors: [clear, page], startPoint: .top, endPoint: .bottom).ignoresSafeArea(edges: .bottom) }
                    .allowsHitTesting(false)
            }
            .background(page)
    }
}

private struct PopupBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.background {
            if colorScheme == .dark { Color.clear.presentationBackground(Color(.systemGroupedBackground)) }
        }
    }
}

extension Double {
    var wholeText: String { NumberFormat.jsRound(self).formatted(.number.locale(Locale(identifier: "en_US"))) }
}

struct EntryDetailTotal: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: Entry
    let nutrients: [ItemMath.Nutrient]
    /// False shows zero, so the number can roll up.
    @State private var isExpanded = false

    var body: some View {
        VStack(spacing: 16) {
            Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { isExpanded.toggle() } } label: {
                HStack(spacing: 8) {
                    NutrientIcon(.kcal)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { title; Spacer(minLength: 0); calories }
                        VStack(alignment: .leading, spacing: 2) { title; calories }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .font(.headline)
                .tapArea(top: 16, leading: 16, bottom: isExpanded ? 8 : 16, trailing: 16)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            if isExpanded {
                ForEach(nutrients, id: \.self) { nutrient in
                    HStack(spacing: 8) {
                        NutrientIcon(nutrient)
                        Text(nutrient.title)
                        Spacer(minLength: 0)
                        Text(ItemMath.total(nutrient, of: entry.items).wholeText + nutrient.unit).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .transition(.opacity)
                }
            }
        }
        .detailCard()
    }

    private var title: Text { Text("Total Calories") }
    private var calories: some View {
        let value = entry.inlineKcal ?? 0
        return Text("\(value.wholeText) cal").monospacedDigit()
            .contentTransition(.numericText(value: value))
            .animation(.easeOut(duration: 0.3), value: value)
    }
}

/// A small sheet as tall as its content.
struct EntryDetailPopup<Content: View>: View {
    struct Confirm {
        let title: String
        var isDisabled = false
        var isBusy = false
        let action: () -> Void
    }

    @Environment(\.dismiss) private var dismiss
    let title: String
    private let confirm: Confirm?
    private let content: Content
    @State private var height: CGFloat

    init(_ title: String, initialHeight: CGFloat, confirm: Confirm? = nil, @ViewBuilder content: () -> Content) {
        (self.title, self.confirm, self.content) = (title, confirm, content())
        _height = State(initialValue: initialHeight)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                content
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }.disabled(confirm?.isBusy == true)
                }
                if let confirm {
                    ToolbarItem(placement: .primaryAction) {
                        if confirm.isBusy {
                            ProgressView().accessibilityLabel("Updating")
                        } else {
                            ConfirmCheck(title: confirm.title, isDisabled: confirm.isDisabled, action: confirm.action)
                        }
                    }
                }
            }
        }
        // The title bar is 76 points tall.
        .presentationDetents([.height(height + 76)])
        .popupBackground()
    }
}

/// The checkmark in a title bar. The system's disabled one is a flat grey disc in dark, so it becomes plain glass with a grey mark.
struct ConfirmCheck: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        if isDisabled, colorScheme == .dark {
            Button(action: action) {
                // A toolbar only keeps the color of a palette symbol.
                Image(systemName: "checkmark").symbolRenderingMode(.palette).foregroundStyle(Color.secondary)
            }
            .accessibilityLabel(title)
            .disabled(true)
        } else {
            Button(title, systemImage: "checkmark", action: action).disabled(isDisabled)
        }
    }
}

/// A row of choices that scrolls to the edges of an `EntryDetailPopup`.
struct EntryDetailChips<Choice: Hashable>: View {
    let choices: [Choice]
    let selection: Choice?
    let title: (Choice) -> String
    let onSelect: (Choice) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) { ForEach(choices, id: \.self, content: chip) }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .padding(.horizontal, -16)
    }

    private func chip(_ choice: Choice) -> some View {
        let isSelected = choice == selection
        return Button { onSelect(choice) } label: {
            Text(title(choice))
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(isSelected ? Color.onAccent : .primary)
                .background(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary.opacity(0.5)), in: .capsule)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
