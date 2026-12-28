import SwiftUI

struct GetStartedView: View {
    let getStarted: () -> Void
    let signIn: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Text("The simplest way\nto track calories.")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
            LandingPhone()
        }
        .padding(.horizontal, 24)
        .readableWidth()
        .safeAreaBar(edge: .bottom) { actions }
        .background(Color(.systemGroupedBackground))
        .toolbar(.hidden, for: .navigationBar)
    }

    private var actions: some View {
        VStack(spacing: 4) {
            Button(action: getStarted) { Text("Get started").font(.headline).frame(maxWidth: .infinity, minHeight: 34) }
                .mainActionStyle()
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            HStack(spacing: 4) {
                Text("Already have an account?").foregroundStyle(.secondary)
                Button(action: signIn) { Text("Sign in").underline().frame(minHeight: 44).contentShape(.rect) }
                    .buttonStyle(.plain)
            }
            .font(.subheadline)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .readableWidth()
    }
}

/// An iPhone running the app: the last line of a note is looked up, then one entry opens.
struct LandingPhone: View {
    private static let frames: [(image: String, seconds: Double)] = [
        ("landing-thinking", 2.6), ("landing-answered", 1.8), ("landing-details", 3.8),
    ]

    @Environment(\.colorScheme) private var colorScheme
    @State private var index = 0

    var body: some View {
        Color.clear
            .overlay(alignment: .top) {
                ZStack {
                    ForEach(Self.frames.indices, id: \.self) { frame in
                        // Earlier frames stay behind the current one, so the phone never turns see-through mid-fade.
                        Image(bundled: Self.frames[frame].image + (colorScheme == .dark ? "-dark" : "")).resizable().scaledToFit().opacity(frame <= index ? 1 : 0)
                    }
                }
                .padding(.horizontal, 8)
                .fixedSize(horizontal: false, vertical: true)
            }
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 104)
                }
            }
            .animation(.smooth(duration: 0.45), value: index)
            .accessibilityHidden(true)
            .task {
                while (try? await Task.sleep(for: .seconds(Self.frames[index].seconds))) != nil {
                    index = (index + 1) % Self.frames.count
                }
            }
    }
}

#Preview { GetStartedView {} signIn: {} }
