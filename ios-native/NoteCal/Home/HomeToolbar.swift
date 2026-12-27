import NoteCalKit
import SwiftData
import SwiftUI

/// Floats above the keyboard.
struct HomeToolbar: View {
    let home: HomeState
    let sheetZoom: Namespace.ID
    let isOnline: Bool
    let isPro: Bool

    var body: some View {
        VStack(spacing: 8) {
            if !isOnline { OfflinePill().transition(.move(edge: .bottom).combined(with: .opacity)) }
            HStack(spacing: 12) {
                addButton.buttonStyle(.plain)
                // A new identity per day, so the digits only roll when the totals of the same day change.
                TotalsBar(date: home.day, sheetZoom: sheetZoom) { home.sheet = .goals }.id(home.day)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .readableWidth()
        .animation(.easeInOut(duration: 0.25), value: isOnline)
    }

    @ViewBuilder private var addButton: some View {
        if isPro {
            Menu {
                item("Scan Barcode", "barcode.viewfinder", .barcode)
                item("Snap Food", "camera", .photo)
                item("Search Foods", "magnifyingglass", .search)
                item("Log Water", "drop", .water)
                item("Log Weight", "scalemass", .weight)
                item("Saved Entries", "bookmark", .savedEntries)
            } label: { addLabel }
            .menuOrder(.fixed)
        } else {
            Button { home.showsPaywall = true } label: { addLabel }
        }
    }

    /// Solid, because the closing menu melts into a glass button and stretches it.
    private var addLabel: some View {
        Label("Add", systemImage: "plus")
            .labelStyle(.iconOnly)
            .font(.title2.weight(.semibold))
            .foregroundStyle(Color.onAccent)
            .frame(width: 52, height: 52)
            .background(Color.accentColor, in: .circle)
            .contentShape(.circle)
    }

    private func item(_ title: String, _ icon: String, _ sheet: HomeSheet) -> some View {
        Button(title, systemImage: icon) { home.sheet = sheet }
    }
}

struct OfflinePill: View {
    var body: some View {
        Label("No connection", systemImage: "icloud.slash")
            .font(.caption.weight(.medium))
            .foregroundStyle(Color(light: .red, dark: .red.mix(with: .white, by: 0.35)))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color(light: .red.opacity(0.1), dark: .red.opacity(0.22)), in: .capsule)
    }
}

#Preview { @Previewable @Namespace var zoom; HomeToolbar(home: HomeState(), sheetZoom: zoom, isOnline: false, isPro: true).modelContainer(for: FoodEntryRecord.self, inMemory: true) }
