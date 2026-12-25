import SwiftUI

struct ProfilePicture: View {
    let url: URL?
    let name: String

    var body: some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { placeholder }
            .frame(width: 44, height: 44)
            .clipShape(.circle)
            .dynamicTypeSize(.large)
            .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Text(name.prefix(1).uppercased())
            .font(.title3.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(
                colors: [Color(hex: 0xB3B5FA), Color(hex: 0x7F80E6)], startPoint: .topLeading, endPoint: .bottomTrailing
            ))
    }
}

#Preview {
    ProfilePicture(url: nil, name: "Edmond")
}
