import SwiftUI

extension Color {
    /// Lighter in dark, where red text is too dim on a raised card.
    static let settingsError = Color(light: .red, dark: .red.mix(with: .white, by: 0.35))
}

extension View {
    func settingsErrorAlert(_ message: Binding<String?>) -> some View {
        alert("Something went wrong", isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }) {} message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
