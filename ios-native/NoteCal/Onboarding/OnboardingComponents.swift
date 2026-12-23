import SwiftUI

extension View {
    func onboardingCard() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
    }
}

struct OnboardingProgress: View {
    let index: Int
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { dot in
                Capsule()
                    .fill(dot <= index ? Color.primary : Color(.systemGray4))
                    .frame(width: dot == index ? 22 : 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(index + 1) of \(count)")
    }
}

struct OptionCard: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let symbol { Image(systemName: symbol).font(.title3).frame(width: 30) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: "checkmark.circle.fill").font(.title3).opacity(isSelected ? 1 : 0)
            }
            .frame(minHeight: 36)
            .onboardingCard()
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary, lineWidth: isSelected ? 2 : 0) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(trigger: isSelected) { _, selected in selected ? .selection : nil }
    }
}
