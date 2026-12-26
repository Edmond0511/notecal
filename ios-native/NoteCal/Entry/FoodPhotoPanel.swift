import NoteCalKit
import SwiftUI

/// A sheet over the photo. It grows from one line into the result, and pulls up into the details.
struct FoodPhotoPanel: View {
    private static let details = PresentationDetent.fraction(0.95)

    @Environment(AppSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let phase: FoodPhotoReview.Phase
    @Binding var showsDetails: Bool
    let onChange: ((inout Entry) -> Void) -> Void
    let onAdd: (Entry) -> Void
    let onRetake: () -> Void
    let onTryAgain: () -> Void
    @State private var adds = 0
    @State private var summaryHeight: CGFloat = 70
    @State private var buttonHeight: CGFloat = 0
    @State private var bottomInset: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                summary
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { summaryHeight = $0 }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .fadesOut(from: isFound ? summaryHeight : .infinity)
                    .accessibilityHidden(showsDetails)
                if case .found(let entry) = phase {
                    details(entry)
                        .fadesIn(from: summaryHeight + 60)
                        .allowsHitTesting(showsDetails)
                        .accessibilityHidden(!showsDetails)
                }
            }
            button.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonHeight = $0 }
        }
        .background {
            // Over a dark part of the photo, plain glass turns grey.
            Color(light: .white.opacity(0.7), dark: .black.opacity(0.2)).ignoresSafeArea()
            Color(.systemGroupedBackground)
                .fadesIn(from: isFound ? summaryHeight + buttonHeight + 60 : .infinity)
                .ignoresSafeArea()
        }
        // It drops to zero while the sheet grows, which would leave the sheet at the wrong height.
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = max(bottomInset, $0) }
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: phase)
        .presentationDetents(isFound ? [small, Self.details] : [small], selection: detent)
        .presentationDragIndicator(isFound ? .visible : .hidden)
        .presentationBackgroundInteraction(.enabled)
        .interactiveDismissDisabled()
        .sensoryFeedback(.impact(weight: .medium), trigger: adds)
    }

    private var detent: Binding<PresentationDetent> {
        Binding { showsDetails ? Self.details : small } set: { showsDetails = $0 == Self.details }
    }

    private var small: PresentationDetent { .height(summaryHeight + buttonHeight) }
    private var isFound: Bool { if case .found = phase { true } else { false } }

    private var summary: some View {
        Group {
            switch phase {
            case .reading:
                Text("Reading your photo").font(.headline).multilineTextAlignment(.center).foregroundStyle(.secondary).shimmering(reduceMotion ? nil : 1.6)
                    .padding(.vertical, 4)
            case .found(let entry): totals(entry)
            case .notFood: Text("No food found").font(.headline)
            case .failed(let message): Text(message).font(.headline).multilineTextAlignment(.center)
            }
        }
        .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
        .frame(maxWidth: .infinity)
        .padding(20)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func totals(_ entry: Entry) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text(entry.rawText).font(.headline).multilineTextAlignment(.center).lineLimit(3)
                HStack(spacing: 8) {
                    NutrientIcon(.kcal, size: 30)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text((entry.inlineKcal ?? 0).wholeText).font(.system(size: 40, weight: .bold)).monospacedDigit()
                        Text("cal").font(.headline).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 8) {
                ForEach([ItemMath.Nutrient.protein, .fat, .carbs], id: \.self) { nutrient in
                    VStack(spacing: 2) {
                        NutrientIcon(nutrient, size: 18)
                        Text(ItemMath.total(nutrient, of: entry.items).wholeText + nutrient.unit).font(.headline).monospacedDigit()
                        Text(nutrient.title).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func details(_ entry: Entry) -> some View {
        EntryDetails(entry: entry) { showsDetails = false } onEdit: { edit, itemID in
            onChange { $0.apply(edit, toItem: itemID) }
        } onCorrect: { item, feedback in
            guard let change = try await ItemStore(session: session)?.correction(of: item, feedback: feedback) else { return }
            onChange { $0.changeItem(item.id, change) }
        }
    }

    @ViewBuilder private var button: some View {
        switch phase {
        case .reading: EmptyView()
        case .found(let entry):
            action("Add") {
                adds += 1
                onAdd(entry)
            }
        case .notFood: action("Retake", onRetake)
        case .failed: action("Try Again", onTryAgain)
        }
    }

    private func action(_ title: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Text(title).frame(maxWidth: .infinity) }
            .mainActionStyle()
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.bottom, max(0, 20 - bottomInset))
    }
}

/// Follows the height of the sheet, so the summary turns into the details under the finger.
private extension View {
    func fadesOut(from height: CGFloat) -> some View {
        visualEffect { view, proxy in
            let extra = Double(max(0, proxy.size.height - height))
            return view.opacity(1 - extra / 80)
        }
    }

    func fadesIn(from height: CGFloat) -> some View {
        visualEffect { view, proxy in
            let extra = Double(max(0, proxy.size.height - height))
            return view.opacity(extra / 100)
        }
    }
}
