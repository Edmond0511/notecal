import NoteCalKit
import SwiftUI

/// Follows onboarding for a signed-out user.
struct SignInView: View {
    let showEmail: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0

    var body: some View {
        VStack(spacing: 20) {
            (Text("Start tracking ") + Text("today.").foregroundStyle(Color.authAccent)).font(.largeTitle.bold())
            SlideCarousel(index: $index)
            ProviderButtons(showEmail: showEmail)
            LegalFooter(showsAttribution: true)
        }
        .padding(.horizontal, 24)
        .padding(.bottom)
        .readableWidth()
        // Hiding the system button also turns off swipe-back, as in RN.
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Back", systemImage: "chevron.backward") {
                    UISelectionFeedbackGenerator().selectionChanged()
                    dismiss()
                }
            }
        }
    }
}

struct SignInSheet: View {
    let showEmail: () -> Void
    @State private var height: CGFloat = 420

    var body: some View {
        VStack(spacing: 28) {
            VStack(spacing: 6) {
                (Text("Welcome ") + Text("Back.").foregroundStyle(Color.authAccent)).font(.largeTitle.bold())
                Text("Sign in to continue tracking.").foregroundStyle(.secondary)
            }
            ProviderButtons(showEmail: showEmail)
            LegalFooter(showsAttribution: true)
        }
        .padding(.horizontal, 24)
        .padding(.top, 36)
        .padding(.bottom)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
    }
}
