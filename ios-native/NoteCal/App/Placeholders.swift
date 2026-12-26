import SwiftUI

struct SplashPlaceholder: View {
    var body: some View {
        // Matches UILaunchScreen in project.yml, so the system launch image hands over without a jump.
        Image("SplashLogo")
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .zIndex(1)
            .transition(.asymmetric(
                insertion: .identity,
                removal: .opacity.animation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.4))
            ))
    }
}

#Preview {
    SplashPlaceholder()
}
