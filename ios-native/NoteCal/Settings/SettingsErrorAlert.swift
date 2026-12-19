import SwiftUI

extension View {
    func settingsErrorAlert(_ message: Binding<String?>) -> some View {
        alert("Something went wrong", isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }) {} message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
