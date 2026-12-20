import SwiftUI

struct GetStartedView: View {
    let getStarted: () -> Void
    let signIn: () -> Void
    @State private var index = 0

    var body: some View {
        VStack(spacing: 24) {
            Slide.all[index].headline
                .font(.title.bold())
                .multilineTextAlignment(.center)
                .frame(minHeight: 80)
                .id(index)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.5), value: index)
            SlideCarousel(index: $index)
            VStack(spacing: 16) {
                Button(action: getStarted) {
                    Label("Get started", systemImage: "arrow.right").labelStyle(TrailingIconLabelStyle())
                }
                .buttonStyle(AuthButtonStyle(filled: true))
                HStack(spacing: 4) {
                    Text("Already have an account?").foregroundStyle(.secondary)
                    Button(action: signIn) { Text("Sign in").underline() }.foregroundStyle(.primary)
                }
                .font(.footnote)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .readableWidth()
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack { configuration.title; configuration.icon }
    }
}

struct Slide {
    let image: String
    let headline: Text

    private init(_ image: String, _ start: String, accent: String, _ end: String) {
        self.image = image
        headline = Text(start) + Text(accent).foregroundStyle(Color.authAccent) + Text(end)
    }

    static let all = [
        Slide("screen-1-notes", "Just write what you ate.\nWe'll do the ", accent: "math", "."),
        Slide("screen-2-nutrition", "Every meal,\n", accent: "broken down", "."),
        Slide("screen-3-search", "Search any\n", accent: "branded", " meal."),
        Slide("screen-4-meal", "Save your meals.\nLog it in ", accent: "seconds", "."),
        Slide("screen-5-progress", "See your day\nin ", accent: "one glance", "."),
    ]
}

struct SlideCarousel: View {
    private struct Autoplay: Equatable { var index: Int, isPaused: Bool }

    @Binding var index: Int
    @GestureState private var isTouching = false

    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                ForEach(Slide.all.indices, id: \.self) { slide in
                    Image(bundled: Slide.all[slide].image)
                        .resizable()
                        .scaledToFit()
                        .opacity(slide == index ? 1 : 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.6), value: index)
            .contentShape(.rect)
            .gesture(swipe)
            .accessibilityHidden(true)
            HStack(spacing: 6) {
                ForEach(Slide.all.indices, id: \.self) { slide in
                    Button { index = slide } label: {
                        Capsule()
                            .fill(slide == index ? Color.primary : Color(.tertiaryLabel))
                            .frame(width: slide == index ? 22 : 6, height: 6)
                            .padding(.vertical, 12)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Slide \(slide + 1)")
                }
            }
            .animation(.easeOut(duration: 0.3), value: index)
        }
        // A new index restarts the timer, so a tapped dot stays for the full time.
        .task(id: Autoplay(index: index, isPaused: isTouching)) {
            guard !isTouching, (try? await Task.sleep(for: .seconds(3.5))) != nil else { return }
            advance(by: 1)
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onEnded { drag in
                let (width, height) = (drag.translation.width, drag.translation.height)
                guard abs(width) > abs(height), abs(width) > 40 || abs(drag.velocity.width) > 400 else { return }
                advance(by: width < 0 ? 1 : -1)
            }
    }

    private func advance(by step: Int) { index = (index + step + Slide.all.count) % Slide.all.count }
}

#Preview { GetStartedView {} signIn: {} }
