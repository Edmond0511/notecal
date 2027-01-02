import NoteCalKit
import os
import SwiftData
import SwiftUI

extension Glass {
    static let home = Glass.regular.interactive()
}

struct HomeView: View {
    private static let logger = Logger(subsystem: "NoteCal", category: "home")

    @Environment(AppSession.self) private var session
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var home: HomeState
    @Namespace private var sheetZoom

    init(listener: any SpeechListening = AppleSpeechListener()) { _home = State(initialValue: HomeState(listener: listener)) }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                DayPager(day: $home.day) { day in
                    DayPage(day: day, session: session)
                        .environment(home)
                        .modelContext(modelContext)
                }
                // Notes scroll behind the glass. A resize would cancel a swipe halfway, so `PillTextView` makes room for the bars and keyboard.
                .ignoresSafeArea()
                .allowsHitTesting(!home.dictation.isActive)
                .background(Color(.systemBackground))
                .overlay(alignment: .top) {
                    Color.clear.frame(height: 12).background { PageFade(edge: .top) }
                }
                HomeToolbar(home: home, sheetZoom: sheetZoom, isOnline: session.isOnline, canUseAI: session.canUseAI, onVoice: startDictation,
                            onRetry: session.retryEntries)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { home.toolbarHeight = $0 }
                    .background { PageFade(edge: .bottom) }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { dayTitle }
                ToolbarItem(placement: .primaryAction) {
                    Button { open(.settings) } label: {
                        Label("Settings", systemImage: "gearshape")
                            .labelStyle(.iconOnly)
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                            .matchedTransitionSource(id: HomeSheet.settings, in: sheetZoom)
                            .glassEffect(.home, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(!home.dictation.isActive)
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .onAppear {
            loadSettings()
            showPendingPaywall()
        }
        .task { await AppleSpeechListener.warmUp() }
        // Only a sign-out or an emptied store gets here, not a sheet, a cover or the background.
        .onDisappear {
            home.listener.getAhead(false)
            home.dictation.cancel()
        }
        .onChange(of: home.day) {
            dismissKeyboard()
            home.dismissDictationMessage()
        }
        .onChange(of: home.isEditing) { if home.isEditing { home.dismissDictationMessage() } }
        .onChange(of: scenePhase) { if scenePhase == .background { home.dictation.finish() } }
        // `onDismiss` is skipped when another sheet opens while Settings is closing.
        .onChange(of: home.sheet) { loadSettings() }
        // Lighter than the haptic of the hold just before it.
        .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: home.dictation.phase) { $1 == .listening }
        .sensoryFeedback(.success, trigger: home.dictatedLines)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in home.refreshToday() }
        .sheet(item: sheet(isCamera: false), onDismiss: loadSettings) { HomeSheetView(sheet: $0, home: home, sheetZoom: sheetZoom) }
        .fullScreenCover(item: sheet(isCamera: true)) { HomeSheetView(sheet: $0, home: home, sheetZoom: sheetZoom) }
        .modifier(BlockedLineOffer(home: home))
        .fullScreenCover(item: $home.paywall) { paywall in
            PaywallView(ranOut: paywall != .plans) { home.paywall = nil }
                .onAppear {
                    guard paywall == .blockedLine, let defaults = session.services?.defaults else { return }
                    BlockedLinePrompt(defaults: defaults).recordOpening(on: DayKeys.key(for: .now))
                }
        }
    }

    private func sheet(isCamera: Bool) -> Binding<HomeSheet?> {
        Binding { home.sheet?.isCamera == isCamera ? home.sheet : nil } set: { new in
            if new != nil || home.sheet?.isCamera == isCamera { home.sheet = new }
        }
    }

    private var dayTitle: some View {
        Button { open(.calendar) } label: {
            Text(DayKeys.title(for: home.day, today: home.today))
                .font(.headline)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .contentShape(.capsule)
                .glassEffect(.home.interactive(false), in: .capsule)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!home.dictation.isActive)
    }

    /// VoiceOver can still press a button that takes no touches.
    private func open(_ sheet: HomeSheet) {
        if !home.dictation.isActive { home.sheet = sheet }
    }

    private func startDictation() {
        guard session.canUseAI else { return home.paywall = .ranOut }
        dismissKeyboard()
        home.startDictation(storedEditor: storedEditor)
    }

    /// For a day that left the screen during its dictation. Nil when the note cannot be read, because a line added to an empty note would replace it.
    private func storedEditor(for day: DayKey) -> NoteEditor? {
        do {
            let editor = NoteEditor(day: day, session: session)
            let documents = try modelContext.fetch(FetchDescriptor<DocumentRecord>(predicate: #Predicate { $0.date == day }))
            editor.storeChanged(to: documents.first?.content ?? "")
            return editor
        } catch {
            Self.logger.error("Could not read a note: \(error.localizedDescription)")
            return nil
        }
    }

    private func loadSettings() {
        do { home.settings = try SettingsStore(session: session)?.current() ?? AppSettings() } catch {
            Self.logger.error("Could not read the settings: \(error.localizedDescription)")
        }
    }

    /// Onboarding finished before the sign-in, so its paywall was put off until now.
    private func showPendingPaywall() {
        guard home.settings.pendingPaywallAfterAuth, let defaults = session.services?.defaults else { return }
        home.paywall = session.subscriptions?.isPro == true ? nil : .plans
        home.settings.pendingPaywallAfterAuth = false
        do { try home.settings.save(to: defaults) } catch {
            Self.logger.error("Could not save the settings: \(error.localizedDescription)")
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Fades the notes into the page behind a bar.
private struct PageFade: View {
    let edge: VerticalEdge

    var body: some View {
        let page = Color(.systemBackground)
        // The top stays solid behind the clock.
        LinearGradient(colors: edge == .top ? [page, page, page.opacity(0)] : [page.opacity(0), page], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: edge == .top ? .top : .bottom)
            .allowsHitTesting(false)
    }
}
