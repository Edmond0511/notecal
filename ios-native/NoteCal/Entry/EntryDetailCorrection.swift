import NoteCalKit
import SwiftUI

/// "Something Off?": asks the AI to correct one item.
struct EntryDetailCorrection: View {
    private static let suggestions = ["Wrong portion", "Wrong food", "Too many calories", "Too few calories"]

    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let onSubmit: (String) async throws -> Void
    @State private var feedback = ""
    @State private var isUpdating = false
    @State private var failure: Failure?
    @State private var submitted = false
    @State private var submitFailures = 0
    @State private var showsPaywall = false

    private struct Failure {
        var title = "Couldn't apply correction"
        var message = "Something went wrong. Please try again."

        init(_ error: any Error) {
            if case NutritionAPIError.needsDetail(let detail) = error { (title, message) = ("Add a bit more detail", detail) }
            guard case NutritionAPIError.rateLimit(let reason, _, _, _, _, _) = error else { return }
            title = "AI limit reached"
            message = reason == .minuteLimit ? "You're moving too fast. Wait a minute and try again." : "Daily AI limit reached. Try again tomorrow."
        }
    }

    var body: some View {
        EntryDetailPopup("Something Off?", initialHeight: 184, confirm: .init(title: "Submit", isDisabled: isEmpty, isBusy: isUpdating, action: submit)) {
            VStack(spacing: 12) {
                EntryDetailChips(choices: Self.suggestions, selection: feedback, title: \.self) { feedback = feedback == $0 ? "" : $0 }
                TextField("Describe the issue...", text: $feedback, axis: .vertical)
                    .lineLimit(4...8)
                    .padding(12)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))
            }
            .disabled(isUpdating)
        }
        .interactiveDismissDisabled(isUpdating)
        .fullScreenCover(isPresented: $showsPaywall) { PaywallView(ranOut: true) { showsPaywall = false } }
        .alert(failure?.title ?? "", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }, presenting: failure) { _ in
        } message: { Text($0.message) }
        .sensoryFeedback(.selection, trigger: feedback) { _, new in Self.suggestions.contains(new) }
        .sensoryFeedback(.success, trigger: submitted)
        .sensoryFeedback(.error, trigger: submitFailures)
    }

    private var isEmpty: Bool { feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func submit() {
        isUpdating = true
        Task {
            defer { isUpdating = false }
            do {
                try await onSubmit(feedback)
                submitted = true
                dismiss()
            } catch {
                if case NutritionAPIError.entitlementRequired = error, !session.canUseAI { return showsPaywall = true }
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
