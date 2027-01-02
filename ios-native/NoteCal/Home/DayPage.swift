import NoteCalKit
import os
import SwiftData
import SwiftUI

struct DayPage: View {
    private static let maxWidth = 560.0

    private let day: DayKey
    private let session: AppSession
    @Environment(HomeState.self) private var home
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var documents: [DocumentRecord]
    @Query private var entries: [FoodEntryRecord]
    @State private var editor: NoteEditor
    @State private var entryTaps = 0

    init(day: DayKey, session: AppSession) {
        self.day = day
        self.session = session
        _documents = Query(filter: #Predicate { $0.date == day })
        _entries = Query(filter: #Predicate { $0.date == day }, sort: [SortDescriptor(\.createdAt), SortDescriptor(\.id)])
        _editor = State(initialValue: NoteEditor(day: day, session: session))
    }

    var body: some View {
        let dictation = home.dictationText(on: day)
        NoteTextView(text: editor.text, pills: pills, sources: sources, toolbarHeight: home.toolbarHeight,
                     onEdit: editor.edit, onFocus: { home.isEditing = $0 }, onTap: openEntry, dictation: dictation)
            .ignoresSafeArea()
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    if editor.text.isEmpty, dictation == nil {
                        Text(DayKeys.placeholder(for: day, today: home.today))
                            .foregroundStyle(.tertiary)
                            .padding(EdgeInsets(NoteTextView.insets))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    FreeEntriesTipBubble(tip: dictation == nil ? freeEntriesTip : nil)
                        .padding(.horizontal, NoteTextView.insets.left)
                }
            }
            .frame(maxWidth: Self.maxWidth)
            .frame(maxWidth: .infinity)
            .onAppear { home.editors[day] = editor }
            .onDisappear { if home.editors[day] === editor { home.editors[day] = nil } }
            .onChange(of: documents.first?.content ?? "", initial: true) { _, content in editor.storeChanged(to: content) }
            .onChange(of: home.settings.enterOnlyMode, initial: true) { _, enterOnly in editor.enterOnly = enterOnly }
            .sensoryFeedback(.impact(weight: .light), trigger: entryTaps)
    }

    private var pills: [EntryPill] {
        EntryPill.pills(for: editor.text, entries: entries.map(\.value), isOnline: session.isOnline, offersTrial: offersTrial)
    }

    private var freeEntriesTip: FreeEntriesTip? {
        // The largest text leaves no room for it above the keyboard.
        guard home.sheet == nil, home.paywall == nil, !(home.isEditing && typeSize.isAccessibilitySize), let tip = session.freeEntriesTip,
              tip.isDue(note: editor.text, day: day, today: home.today) else { return nil }
        return tip
    }

    private var offersTrial: Bool { session.subscriptions.map { PaywallPlans($0).offersTrial } ?? false }

    private var sources: [EntryPill.ID: [LookupSource]] {
        guard let found = session.services?.queue.sources else { return [:] }
        return Dictionary(uniqueKeysWithValues: entries.filter { $0.status == .pending }.map { ($0.id, found[$0.id]) })
    }

    private func openEntry(id: String) {
        guard !home.dictation.isActive else { return }
        entryTaps += 1
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        if entry.status != .error {
            home.sheet = .entry(id: id)
        } else if entry.errorReason == .entitlement_required {
            home.paywall = .ranOut
        } else {
            session.retryEntries([id])
        }
    }
}

extension AppSession {
    func retryEntries(_ ids: [String]) {
        Task {
            do {
                for id in ids { try await EntryStore(session: self)?.retry(id: id) }
            } catch {
                Logger(subsystem: "NoteCal", category: "home").error("Could not retry an entry: \(error.localizedDescription)")
            }
        }
    }
}

extension NoteEditor {
    convenience init(day: DayKey, session: AppSession) {
        self.init(save: { try await EntryStore(session: session)?.saveDocument(date: day, content: $0) },
                  apply: { try await EntryStore(session: session)?.applyDocument(date: day, content: $0) })
    }
}

private extension EdgeInsets {
    init(_ insets: UIEdgeInsets) { self.init(top: insets.top, leading: insets.left, bottom: insets.bottom, trailing: insets.right) }
}
