import NoteCalKit
import SwiftUI

struct AppearanceSection: View {
    @AppStorage(AppearanceSetting.key) private var appearance = AppearanceSetting.system

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 0) {
                ForEach(AppearanceSetting.allCases, id: \.self, content: option)
            }
            .padding(.vertical, 8)
            // The three labels share one row, which larger text does not fit.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .sensoryFeedback(.selection, trigger: appearance)
        } header: {
            Text("Appearance")
        } footer: {
            Text("System follows your iPhone setting.")
        }
    }

    private func option(_ setting: AppearanceSetting) -> some View {
        let isSelected = appearance == setting
        return Button { appearance = setting } label: {
            VStack(spacing: 10) {
                AppearancePicture(setting: setting)
                Text(setting.rawValue.capitalized).font(.subheadline).lineLimit(1)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct AppearancePicture: View {
    let setting: AppearanceSetting
    private let shape = RoundedRectangle(cornerRadius: 18)

    var body: some View {
        ZStack {
            if setting != .dark { MiniHome(isDark: false) }
            if setting != .light {
                MiniHome(isDark: true).mask {
                    HStack(spacing: 0) {
                        if setting == .system { Color.clear }
                        Color.black
                    }
                }
            }
        }
        .frame(width: 84, height: 132)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.quaternary) }
        .accessibilityHidden(true)
    }
}

private struct MiniHome: View {
    let isDark: Bool

    private var ink: Color { isDark ? .white : .black }
    private var bar: Color { isDark ? Color(.systemGray5) : .white }

    var body: some View {
        VStack(spacing: 7) {
            Capsule().fill(bar).frame(width: 26, height: 9).padding(.bottom, 4)
            ForEach([34.0, 42, 28], id: \.self) { width in
                HStack {
                    Capsule().fill(ink).frame(width: width)
                    Spacer()
                    Capsule().fill(ink.opacity(0.35)).frame(width: 12)
                }
                .frame(height: 4)
            }
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(ink).frame(width: 15)
                HStack(spacing: 5) {
                    ForEach([ItemMath.Nutrient.kcal, .protein, .fat, .carbs], id: \.self) { Circle().fill($0.color).frame(width: 6) }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 17)
                .background(bar, in: .capsule)
            }
        }
        .padding(8)
        .background(isDark ? .black : Color(.systemGray6))
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}
