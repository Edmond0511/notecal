import SwiftUI

struct ProfilePicture: View {
    let url: URL?
    let name: String?

    var body: some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { placeholder }
            .frame(width: 44, height: 44)
            .clipShape(.circle)
            .dynamicTypeSize(.large)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var placeholder: some View {
        if let letter = name?.first {
            Text(letter.uppercased())
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(LinearGradient(
                    colors: [Color(hex: 0xB3B5FA), Color(hex: 0x7F80E6)], startPoint: .topLeading, endPoint: .bottomTrailing
                ))
        } else {
            SettingsIcon.person
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGray5))
        }
    }
}

#Preview {
    HStack {
        ProfilePicture(url: nil, name: "Edmond")
        ProfilePicture(url: nil, name: nil)
    }
}
