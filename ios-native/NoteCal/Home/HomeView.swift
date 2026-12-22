import NoteCalKit
import os
import SwiftData
import SwiftUI

extension Glass {
    /// Untinted glass looks plain white on Home's pale background.
    static let home = Glass.regular.tint(Color(white: 0.35).opacity(0.08)).interactive()
}

struct HomeView: View {
    private static let logger = Logger(subsystem: "NoteCal", category: "home")

    @Environment(AppSession.self) private var session
    @Environment(\.modelContext) private var modelContext
    @State private var home = HomeState()
    @Namespace private var sheetZoom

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
                .background(Color(.systemGroupedBackground))
                HomeToolbar(home: home, sheetZoom: sheetZoom, isOnline: session.isOnline, isPro: session.subscriptions?.isPro == true)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { home.toolbarHeight = $0 }
                    .background {
                        LinearGradient(colors: [Color(.systemGroupedBackground).opacity(0), Color(.systemGroupedBackground)], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .bottom)
                            .allowsHitTesting(false)
                    }
                if let toast = home.photoAnalysis.toast {
                    PhotoToast(state: toast, onDismiss: home.photoAnalysis.dismiss)
                        .padding(.bottom, home.toolbarHeight + 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.25), value: home.photoAnalysis.toast)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { dayNavigation }
                ToolbarItem(placement: .primaryAction) {
                    Button { home.sheet = .settings } label: {
                        Label("Settings", systemImage: "gearshape")
                            .labelStyle(.iconOnly)
                            .frame(width: 44, height: 44)
                            .contentShape(.circle)
                            .matchedTransitionSource(id: HomeSheet.settings, in: sheetZoom)
                            .glassEffect(.home, in: .circle)
                    }
                    .buttonStyle(.plain)
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .onAppear {
            loadSettings()
            showPendingPaywall()
        }
        .onChange(of: home.day) { dismissKeyboard() }
        .sensoryFeedback(.impact(weight: .light), trigger: home.day)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in home.refreshToday() }
        .sheet(item: $home.sheet, onDismiss: loadSettings) { HomeSheetView(sheet: $0, home: home, sheetZoom: sheetZoom) }
        .fullScreenCover(isPresented: $home.showsPaywall) { PaywallView { home.showsPaywall = false } }
    }

    private var dayNavigation: some View {
        HStack(spacing: 12) {
            Button("Previous day", systemImage: "chevron.left") { slide(days: -1) }
            Button(DayKeys.title(for: home.day, today: home.today)) { home.sheet = .calendar }
                .font(.headline)
                .foregroundStyle(.primary)
                .matchedTransitionSource(id: HomeSheet.calendar, in: sheetZoom)
            Button("Next day", systemImage: "chevron.right") { slide(days: 1) }
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, 16)
        .frame(height: 44)
        .glassEffect(.home, in: .capsule)
    }

    private func slide(days: Int) { withTransaction(\.slidesToDay, true) { home.move(days: days) } }

    private func loadSettings() {
        do { home.settings = try SettingsStore(session: session)?.current() ?? AppSettings() } catch {
            Self.logger.error("Could not read the settings: \(error.localizedDescription)")
        }
    }

    /// Onboarding finished before the sign-in, so its paywall was put off until now.
    private func showPendingPaywall() {
        guard home.settings.pendingPaywallAfterAuth, let defaults = session.services?.defaults else { return }
        home.showsPaywall = session.subscriptions?.isPro != true
        home.settings.pendingPaywallAfterAuth = false
        do { try home.settings.save(to: defaults) } catch {
            Self.logger.error("Could not save the settings: \(error.localizedDescription)")
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
