import SwiftUI

enum SettingsIcon: String, CaseIterable, View {
    case person, sliders, flag, target, scale, bell, heart, info, document, shield
    case enter, water, calendar, cloud, eraser, pro, meal, open

    var body: some View { SettingsIconImage(name: "settings-\(rawValue)") }
}

private struct SettingsIconImage: View {
    let name: String
    @ScaledMetric private var size = 24.0

    var body: some View {
        Image(name).resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

#Preview {
    HStack { ForEach(SettingsIcon.allCases, id: \.self) { $0 } }
}
