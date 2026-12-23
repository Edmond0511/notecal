import NoteCalKit
import os
import SwiftData
import SwiftUI

struct DayPage: View {
    private static let maxWidth = 560.0
    private static let logger = Logger(subsystem: "NoteCal", category: "home")

    private let day: DayKey
    private let session: AppSession
    @Environment(HomeState.self) private var home
    @Query private var documents: [DocumentRecord]
    @Query private var entries: [FoodEntryRecord]
    @State private var editor: NoteEditor
    @State private var entryTaps = 0

    init(day: DayKey, session: AppSession) {
        self.day = day
        self.session = session
        _documents = Query(filter: #Predicate { $0.date == day })
        _entries = Query(filter: #Predicate { $0.date == day }, sort: [SortDescriptor(\.createdAt), SortDescriptor(\.id)])
        _editor = State(initialValue: NoteEditor(
            save: { try await EntryStore(session: session)?.saveDocument(date: day, content: $0) },
            apply: { try await EntryStore(session: session)?.applyDocument(date: day, content: $0) }))
    }

    var body: some View {
        NoteTextView(text: editor.text, pills: pills, sources: sources, toolbarHeight: home.toolbarHeight,
                     canEdit: canEdit, onEdit: editor.edit, onFocus: { home.isEditing = $0 }, onTap: openEntry)
            .ignoresSafeArea()
            .overlay(alignment: .topLeading) {
                if editor.text.isEmpty {
                    Text(DayKeys.placeholder(for: day, today: home.today))
                        .foregroundStyle(.tertiary)
                        .padding(EdgeInsets(NoteTextView.insets))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: Self.maxWidth)
            .frame(maxWidth: .infinity)
            .onChange(of: documents.first?.content ?? "", initial: true) { _, content in editor.storeChanged(to: content) }
            .onChange(of: home.settings.enterOnlyMode, initial: true) { _, enterOnly in editor.enterOnly = enterOnly }
            .sensoryFeedback(.impact(weight: .light), trigger: entryTaps)
    }

    private var pills: [EntryPill] {
        EntryPill.pills(for: editor.text, entries: entries.map(\.value), isOnline: session.isOnline)
    }

    private var sources: [EntryPill.ID: [LookupSource]] {
        guard let found = session.services?.queue.sources else { return [:] }
        return Dictionary(uniqueKeysWithValues: entries.filter { $0.status == .pending }.map { ($0.id, found[$0.id]) })
    }

    private func openEntry(id: String) {
        entryTaps += 1
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        if entry.status != .error {
            home.sheet = .entry(id: id)
        } else if entry.errorReason == .entitlement_required {
            home.showsPaywall = true
        } else {
            Task {
                do { try await EntryStore(session: session)?.retry(id: id) } catch {
                    Self.logger.error("Could not retry an entry: \(error.localizedDescription)")
                }
            }
        }
    }

    private func canEdit() -> Bool {
        if session.subscriptions?.isPro == true { return true }
        home.showsPaywall = true
        return false
    }
}

private extension EdgeInsets {
    init(_ insets: UIEdgeInsets) { self.init(top: insets.top, leading: insets.left, bottom: insets.bottom, trailing: insets.right) }
}
