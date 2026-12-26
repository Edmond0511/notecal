import NoteCalKit
import SwiftUI

/// Floats over the photo and grows from one line into the result.
struct FoodPhotoPanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let phase: FoodPhotoReview.Phase
    let onAdd: (FoodPhotoResult) -> Void
    let onRetake: () -> Void
    let onTryAgain: () -> Void
    @State private var adds = 0

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .glassEffect(.regular.tint(Color(light: .white.opacity(0.7), dark: .black.opacity(0.2))), in: .rect(cornerRadius: 40))
        .sensoryFeedback(.impact(weight: .medium), trigger: adds)
        .accessibilityElement(children: .contain)
    }

    private var content: some View {
        Group {
            switch phase {
            case .reading:
                Text("Reading your photo").font(.headline).multilineTextAlignment(.center).foregroundStyle(.secondary).shimmering(reduceMotion ? nil : 1.6)
                    .padding(.vertical, 4)
            case .found(let result): found(result)
            case .notFood: failure("No food found", action: "Retake", onRetake)
            case .failed(let message): failure(message, action: "Try Again", onTryAgain)
            }
        }
        .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
        .frame(maxWidth: .infinity)
        .padding(20)
    }

    private func found(_ result: FoodPhotoResult) -> some View {
        VStack(spacing: 24) {
            VStack(spacing: 4) {
                Text(result.name).font(.headline).multilineTextAlignment(.center).lineLimit(3)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(result.totals.kcal.wholeText).font(.system(size: 40, weight: .bold)).monospacedDigit()
                    Text("cal").font(.headline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 8) {
                ForEach([ItemMath.Nutrient.protein, .fat, .carbs], id: \.self) { nutrient in
                    VStack(spacing: 2) {
                        NutrientIcon(nutrient, size: 18)
                        Text((nutrient.value(in: result.totals) ?? 0).wholeText + nutrient.unit).font(.headline).monospacedDigit()
                        Text(nutrient.title).font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            action("Add") {
                adds += 1
                onAdd(result)
            }
        }
    }

    private func failure(_ message: String, action title: String, _ perform: @escaping () -> Void) -> some View {
        VStack(spacing: 24) {
            Text(message).font(.headline).multilineTextAlignment(.center)
            action(title, perform)
        }
    }

    private func action(_ title: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Text(title).frame(maxWidth: .infinity) }
            .mainActionStyle()
            .controlSize(.large)
    }
}
