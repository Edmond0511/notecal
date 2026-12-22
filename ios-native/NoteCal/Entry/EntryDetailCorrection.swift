import NoteCalKit
import SwiftUI

/// "Something Off?": asks the AI to correct one item.
struct EntryDetailCorrection: View {
    private static let suggestions = ["Wrong portion", "Wrong food", "Too many calories", "Too few calories"]

    @Environment(\.dismiss) private var dismiss
    let onSubmit: (String) async throws -> Void
    @State private var feedback = ""
    @State private var isUpdating = false
    @State private var failure: Failure?
    @State private var submitted = false
    @State private var submitFailures = 0
    @FocusState private var isFocused: Bool

    private struct Failure {
        var title = "Couldn't apply correction"
        var message = "Something went wrong. Please try again."

        init(_ error: any Error) {
            guard case NutritionAPIError.rateLimit(let reason, _, _, _, _, _) = error else { return }
            title = "AI limit reached"
            message = reason == .minuteLimit ? "You're moving too fast. Wait a minute and try again." : "Daily AI limit reached. Try again tomorrow."
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("What's wrong?") {
                    TextField("Describe the issue...", text: $feedback, axis: .vertical).lineLimit(4...8).focused($isFocused)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(Self.suggestions, id: \.self) { suggestion in
                                Toggle(suggestion, isOn: Binding { feedback == suggestion } set: { feedback = $0 ? suggestion : "" })
                            }
                        }
                        .toggleStyle(.button)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    }
                }
                Button(action: submit) { Text(isUpdating ? "Updating..." : "Submit").frame(maxWidth: .infinity) }
                    .disabled(feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .disabled(isUpdating)
            .navigationTitle("Fix Issue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isUpdating) }
            }
        }
        .interactiveDismissDisabled(isUpdating)
        .onAppear { isFocused = true }
        .alert(failure?.title ?? "", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }, presenting: failure) { _ in
        } message: { Text($0.message) }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.success, trigger: submitted)
        .sensoryFeedback(.error, trigger: submitFailures)
    }

    private func submit() {
        isUpdating = true
        Task {
            defer { isUpdating = false }
            do {
                try await onSubmit(feedback)
                submitted = true
                dismiss()
            } catch {
                submitFailures += 1
                failure = Failure(error)
            }
        }
    }
}

#Preview {
    EntryDetailCorrection { _ in
        try await Task.sleep(for: .seconds(1))
        throw NutritionAPIError.rateLimit(reason: .minuteLimit)
    }
}
