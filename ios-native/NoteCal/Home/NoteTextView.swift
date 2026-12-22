import NoteCalKit
import SwiftUI

struct NoteTextView: UIViewRepresentable {
    /// The right side is free for the calorie pills.
    static let insets = UIEdgeInsets(top: 12, left: 20, bottom: 12, right: 100)

    let text: String
    let pills: [EntryPill]
    let mode: EntryMode
    /// The toolbar covers this much of the text above the keyboard.
    let toolbarHeight: Double
    /// Asked before every focus, also by hardware keyboards and VoiceOver.
    let canEdit: () -> Bool
    let onEdit: (String) -> Void
    let onFocus: (Bool) -> Void
    let onTap: (EntryPill.ID) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PillTextView {
        let view = PillTextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        (view.textContainerInset, view.textContainer.lineFragmentPadding) = (Self.insets, 0)
        (view.autocorrectionType, view.spellCheckingType) = (.no, .no)
        (view.alwaysBounceVertical, view.keyboardDismissMode) = (true, .interactive)
        view.adjustsFontForContentSizeCategory = true
        view.typingAttributes = Self.attributes
        view.followKeyboard()
        return view
    }

    func updateUIView(_ view: PillTextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { Self.show(text, cursor: view.selectedRange.location, in: view) }
        view.toolbarHeight = toolbarHeight
        view.show(pills, onTap: onTap)
    }

    private static var attributes: [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        return [.font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label, .paragraphStyle: style]
    }

    private static func show(_ text: String, cursor: Int, in view: UITextView) {
        view.attributedText = NSAttributedString(string: text, attributes: attributes)
        view.typingAttributes = attributes
        view.selectedRange = NSRange(location: min(cursor, text.utf16.count), length: 0)
    }

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var parent: NoteTextView

        init(_ parent: NoteTextView) { self.parent = parent }

        func textViewShouldBeginEditing(_ view: UITextView) -> Bool { parent.canEdit() }
        func textViewDidBeginEditing(_ view: UITextView) { parent.onFocus(true) }
        func textViewDidEndEditing(_ view: UITextView) { parent.onFocus(false) }
        func textViewDidChange(_ view: UITextView) { parent.onEdit(view.text) }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            guard parent.mode == .dash, view.markedTextRange == nil,
                  let rewrite = NoteEditing.dashRewrite(of: view.text, range: range, replacement: replacement) else { return true }
            NoteTextView.show(rewrite.text, cursor: rewrite.cursor, in: view)
            parent.onEdit(rewrite.text)
            return false
        }
    }
}

/// Keeps one pill at the end of each entry's first row. As subviews they scroll with the text.
final class PillTextView: UITextView {
    private static let trailing = 10.0
    private static let gap = 8.0

    var toolbarHeight = 0.0
    private var pills: [EntryPill] = []
    private var pillViews: [EntryPill.ID: UIView & UIContentView] = [:]
    // Updated in place so SwiftUI sees a state change and can animate it; a new configuration would replace the view.
    private var pillModels: [EntryPill.ID: EntryPillModel] = [:]

    func show(_ newPills: [EntryPill], onTap: @escaping (EntryPill.ID) -> Void) {
        for (id, view) in pillViews where !newPills.contains(where: { $0.id == id }) {
            view.removeFromSuperview()
            pillViews[id] = nil
            pillModels[id] = nil
        }
        for pill in newPills where pillViews[pill.id] == nil || !pills.contains(pill) {
            if let model = pillModels[pill.id] {
                model.content = pill.content
            } else {
                let model = EntryPillModel(content: pill.content)
                let view = UIHostingConfiguration { EntryPillView(model: model) { onTap(pill.id) } }.margins(.all, 0).makeContentView()
                pillModels[pill.id] = model
                pillViews[pill.id] = view
                addSubview(view)
            }
        }
        pills = newPills
        setNeedsLayout()
    }

    func followKeyboard() {
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChange), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let keyboard = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let superview, let window else { return }
        let covered = superview.convert(frame, to: window).maxY - keyboard.minY
        contentInset.bottom = covered > 0 ? covered + toolbarHeight : 0
        verticalScrollIndicatorInsets.bottom = contentInset.bottom
        if isFirstResponder { scrollRangeToVisible(selectedRange) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let sizes = pillViews.mapValues { $0.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize) }
        // Text wraps before the widest pill, so the two never overlap.
        let widest = sizes.values.map(\.width).max() ?? 0
        let right = max(NoteTextView.insets.right, (widest + Self.trailing + Self.gap).rounded(.up))
        if textContainerInset.right != right { textContainerInset.right = right }
        for pill in pills {
            guard let view = pillViews[pill.id], let size = sizes[pill.id],
                  let start = position(from: beginningOfDocument, offset: pill.offset) else { continue }
            let row = caretRect(for: start)
            view.frame = CGRect(x: bounds.width - Self.trailing - size.width, y: row.midY - size.height / 2, width: size.width, height: size.height)
        }
    }

    /// A tap on a pill must not move the cursor or open the keyboard.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture is UITapGestureRecognizer, pillViews.values.contains(where: { $0.frame.contains(gesture.location(in: self)) }) { return false }
        return super.gestureRecognizerShouldBegin(gesture)
    }
}
