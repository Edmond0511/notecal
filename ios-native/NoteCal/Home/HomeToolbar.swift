import NoteCalKit
import SwiftUI

/// Floats above the keyboard. The daily totals will replace the Goals button.
struct HomeToolbar: View {
    let home: HomeState
    let isOnline: Bool
    let isPro: Bool

    var body: some View {
        VStack(spacing: 8) {
            if !isOnline { OfflinePill().transition(.move(edge: .bottom).combined(with: .opacity)) }
            HStack {
                addButton
                    .font(.title2.weight(.semibold))
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.circle)
                Spacer()
                Button("Daily Progress", systemImage: "chart.bar.fill") { home.sheet = .goals }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
            .controlSize(.large)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .animation(.easeInOut(duration: 0.25), value: isOnline)
    }

    @ViewBuilder private var addButton: some View {
        if isPro {
            Menu("Add", systemImage: "plus") {
                item("Scan Barcode", "barcode.viewfinder", .barcode)
                item("Snap Food", "camera", .photo)
                item("Search Foods", "magnifyingglass", .search)
                item("Log Water", "drop", .water)
                item("Log Weight", "scalemass", .weight)
                item("Saved Entries", "bookmark", .savedEntries)
            }
            .menuOrder(.fixed)
        } else {
            Button("Add", systemImage: "plus") { home.showsPaywall = true }
        }
    }

    private func item(_ title: String, _ icon: String, _ sheet: HomeSheet) -> some View {
        Button(title, systemImage: icon) { home.sheet = sheet }
    }
}

struct OfflinePill: View {
    var body: some View {
        Label("No connection", systemImage: "icloud.slash")
            .font(.caption.weight(.medium))
            .foregroundStyle(.red)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(.red.opacity(0.1), in: .capsule)
    }
}

#Preview { HomeToolbar(home: HomeState(), isOnline: false, isPro: true) }
