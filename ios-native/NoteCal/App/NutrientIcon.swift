import NoteCalKit
import SwiftUI

struct NutrientIcon: View {
    let nutrient: ItemMath.Nutrient
    @ScaledMetric private var size: Double

    init(_ nutrient: ItemMath.Nutrient, size: Double = 22) {
        self.nutrient = nutrient
        _size = ScaledMetric(wrappedValue: size)
    }

    var body: some View {
        Image("nutrient-\(nutrient.rawValue)")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(LinearGradient(colors: [nutrient.lightColor, nutrient.color], startPoint: .topLeading, endPoint: .bottomTrailing))
            .accessibilityHidden(true)
    }
}

extension ItemMath.Nutrient {
    var color: Color {
        switch self {
        case .kcal: Color(hex: 0xF56F7C)
        case .protein: Color(hex: 0x7F80E6)
        case .fat: Color(hex: 0xF7A35C)
        case .carbs: Color(hex: 0x4FB5A5)
        case .fiber: Color(hex: 0x93BD5A)
        case .sugar: Color(hex: 0xEA74A8)
        case .sodium: Color(hex: 0x8D93B8)
        case .potassium: Color(hex: 0xDCB544)
        case .water: Color(hex: 0x4FA6DC)
        }
    }

    fileprivate var lightColor: Color {
        switch self {
        case .kcal: Color(hex: 0xFFB199)
        case .protein: Color(hex: 0xB3B5FA)
        case .fat: Color(hex: 0xFFD68A)
        case .carbs: Color(hex: 0x96DCCB)
        case .fiber: Color(hex: 0xC9E09A)
        case .sugar: Color(hex: 0xFFB3D1)
        case .sodium: Color(hex: 0xBFC3DA)
        case .potassium: Color(hex: 0xF8E08C)
        case .water: Color(hex: 0x9AD6F5)
        }
    }
}

private extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

#Preview {
    HStack { ForEach(ItemMath.Nutrient.allCases, id: \.self) { NutrientIcon($0) } }
}
