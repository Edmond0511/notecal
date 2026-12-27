import NoteCalCore
import NoteCalKit
import SwiftUI

struct NoteTextView: UIViewRepresentable {
    /// The right side is free for the calorie pills.
    static let insets = UIEdgeInsets(top: 12, left: 20, bottom: 12, right: 100)
    static let lineSpacing = 5.0

    let text: String
    let pills: [EntryPill]
    let sources: [EntryPill.ID: [LookupSource]]
    /// The toolbar covers this much of the text, above the keyboard or the bottom safe area.
    let toolbarHeight: Double
    /// Asked before every focus, also by hardware keyboards and VoiceOver.
    let canEdit: () -> Bool
    let onEdit: (String) -> Void
    let onFocus: (Bool) -> Void
    let onTap: (EntryPill.ID) -> Void
    /// Shown as the last line until it is finished. Nil when idle; never passed to `onEdit`.
    var dictation: DictationText?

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
        view.addTapsNearPills()
        view.addDictationCaret()
        return view
    }

    func updateUIView(_ view: PillTextView, context: Context) {
        context.coordinator.parent = self
        if dictation != nil || view.isDictating {
            view.show(dictation, after: text)
        } else if view.text != text {
            Self.show(text, cursor: view.selectedRange.location, in: view)
        }
        view.toolbarHeight = toolbarHeight
        view.show(pills, sources: sources, onTap: onTap)
    }

    static var attributes: [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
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

        func textViewShouldBeginEditing(_ view: UITextView) -> Bool { parent.dictation == nil && parent.canEdit() }
        func textViewDidChangeSelection(_ view: UITextView) { (view as? PillTextView)?.folder.cursorMoved() }

        func textViewDidBeginEditing(_ view: UITextView) {
            (view as? PillTextView)?.folder.isEditing = true
            parent.onFocus(true)
        }

        func textViewDidEndEditing(_ view: UITextView) {
            (view as? PillTextView)?.folder.isEditing = false
            parent.onFocus(false)
        }

        func textViewDidChange(_ view: UITextView) {
            guard parent.dictation == nil else { return }
            (view as? PillTextView)?.folder.textEdited()
            parent.onEdit(view.text)
        }
    }
}

/// Keeps one pill at the end of each entry's first row. As subviews they scroll with the text.
final class PillTextView: UITextView {
    private static let trailing = 10.0
    private static let gap = 8.0
    private static let hitHeight = 44.0
    private static let hitLeading = 24.0

    var toolbarHeight = 0.0 {
        didSet {
            guard toolbarHeight != oldValue else { return }
            updateBottomInset()
            followsDictation = isDictating
        }
    }
    private var keyboardOverlap = 0.0
    private var pills: [EntryPill] = []
    private var pillViews: [EntryPill.ID: UIView & UIContentView] = [:]
    // Updated in place so SwiftUI sees a state change and can animate it; a new configuration would replace the view.
    private var pillModels: [EntryPill.ID: EntryPillModel] = [:]
    private var onTap: (EntryPill.ID) -> Void = { _ in }
    /// Takes the taps near a pill. A tap recognizer on the text view itself stops its taps from starting an edit.
    private let nearPillTarget = UIView()
    private(set) lazy var folder = LineFolder(view: self)
    /// Where the dictated line starts, and the cursor to put back after it.
    private var live: (start: Int, cursor: Int)?
    private var note = ""
    private var followsDictation = false
    private let dictationCaret = UIView()
    var isDictating: Bool { live != nil }

    /// The dictated words are left out, or VoiceOver could read each change.
    override var accessibilityValue: String? {
        get { isDictating ? note : super.accessibilityValue }
        set { super.accessibilityValue = newValue }
    }

    /// Changes only the lines that differ, so the folded lines above stay as they are.
    func show(_ dictation: DictationText?, after note: String) {
        if !isDictating { resignFirstResponder() }
        let cursor = live?.cursor ?? selectedRange.location
        var lines = note.components(separatedBy: "\n")
        if dictation != nil {
            // The same place where `NoteEditor.addLine` puts the finished line.
            if lines.last?.allSatisfy(\.isWhitespace) == true { lines.removeLast() }
            lines.append("")
        }
        let shown = NSMutableAttributedString(string: lines.joined(separator: "\n"), attributes: NoteTextView.attributes)
        let start = shown.length
        if let dictation {
            let gap = dictation.settled.isEmpty || dictation.fresh.isEmpty ? "" : " "
            shown.append(NSAttributedString(string: dictation.settled + gap, attributes: NoteTextView.attributes))
            let fresh = NoteTextView.attributes.merging([.foregroundColor: UIColor.secondaryLabel]) { $1 }
            shown.append(NSAttributedString(string: dictation.fresh, attributes: fresh))
        }
        // Other updates, such as a finished lookup, leave the user's scrolling alone.
        if !isDictating || shown.string != textStorage.string { followsDictation = true }
        let kept = min(live?.start ?? .max, Self.sameLines(textStorage.string as NSString, shown.string as NSString))
        let changed = shown.attributedSubstring(from: NSRange(location: kept, length: shown.length - kept))
        textStorage.replaceCharacters(in: NSRange(location: kept, length: textStorage.length - kept), with: changed)
        self.note = note
        live = dictation == nil ? nil : (start, cursor)
        dictationCaret.isHidden = !isDictating
        if !isDictating { selectedRange = NSRange(location: min(cursor, textStorage.length), length: 0) }
        typingAttributes = NoteTextView.attributes
    }

    /// The length of the lines that both texts start with.
    private static func sameLines(_ old: NSString, _ new: NSString) -> Int {
        let same = (old.commonPrefix(with: new as String, options: .literal) as NSString).length
        let endsLine = [old, new].allSatisfy { same == $0.length || $0.character(at: same) == 10 }
        return endsLine ? same : new.lineRange(for: NSRange(location: same, length: 0)).location
    }

    func addDictationCaret() {
        (dictationCaret.backgroundColor, dictationCaret.isHidden, dictationCaret.isUserInteractionEnabled) = (.label, true, false)
        addSubview(dictationCaret)
    }

    func show(_ newPills: [EntryPill], sources: [EntryPill.ID: [LookupSource]], onTap: @escaping (EntryPill.ID) -> Void) {
        self.onTap = onTap
        folder.show(newPills, isFirst: { pillViews[$0] == nil })
        for (id, view) in pillViews where !newPills.contains(where: { $0.id == id }) {
            view.removeFromSuperview()
            pillViews[id] = nil
            pillModels[id] = nil
        }
        for pill in newPills where pillViews[pill.id] == nil || !pills.contains(pill) {
            if let model = pillModels[pill.id] {
                if pill.content == .calculating { model.sources = [] }
                model.content = pill.content
            } else {
                let model = EntryPillModel(content: pill.content)
                let view = UIHostingConfiguration { EntryPillView(model: model) { onTap(pill.id) } }.margins(.all, 0).makeContentView()
                pillModels[pill.id] = model
                pillViews[pill.id] = view
                addSubview(view)
            }
        }
        // The queue drops an entry's sources just before its value is saved. The pill keeps them, so both leave together.
        for (id, found) in sources where !found.isEmpty { pillModels[id]?.sources = found }
        for (row, pill) in newPills.enumerated() { pillModels[pill.id]?.row = row }
        pills = newPills
        setNeedsLayout()
    }

    func followKeyboard() {
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChange), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let keyboard = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let superview, let window else { return }
        // The scroll view already adds the safe area to its insets.
        keyboardOverlap = max(0, superview.convert(frame, to: window).maxY - keyboard.minY - safeAreaInsets.bottom)
        updateBottomInset()
        // `scrollRangeToVisible` overshoots by the height of the bar that the text scrolls behind.
        if isFirstResponder, let cursor = selectedTextRange?.end { scrollRectToVisible(caretRect(for: cursor), animated: false) }
    }

    private func updateBottomInset() {
        contentInset.bottom = keyboardOverlap + toolbarHeight
        verticalScrollIndicatorInsets.bottom = contentInset.bottom
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let sizes = pillViews.mapValues { $0.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize) }
        // Text wraps before the widest pill, so the two never overlap.
        let widest = sizes.values.map(\.width).max() ?? 0
        let right = max(NoteTextView.insets.right, (widest + Self.trailing + Self.gap).rounded(.up))
        if textContainerInset.right != right { textContainerInset.right = right }
        folder.layout()
        for pill in pills {
            guard let view = pillViews[pill.id], let size = sizes[pill.id],
                  let start = position(from: beginningOfDocument, offset: pill.offset) else { continue }
            let row = caretRect(for: start)
            view.frame = CGRect(x: bounds.width - Self.trailing - size.width, y: row.midY - size.height / 2, width: size.width, height: size.height)
            let rowEnd = tokenizer.position(from: start, toBoundary: .line, inDirection: .storage(.forward)) ?? start
            let textEnd = folder.nameEnd(of: pill.id) ?? caretRect(for: rowEnd).maxX
            let room = view.frame.minX - textEnd - Self.gap
            if let model = pillModels[pill.id], model.room != room { model.room = room }
        }
        if isDictating { dictationCaret.frame = caretRect(for: endOfDocument) }
        if isDictating, followsDictation {
            followsDictation = false
            scrollRectToVisible(dictationCaret.frame, animated: false)
        }
    }

    func addTapsNearPills() {
        nearPillTarget.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tappedNearPill)))
        addSubview(nearPillTarget)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard hit != nil, !isOnPill(point), pill(near: point) != nil else { return hit }
        return nearPillTarget
    }

    @objc private func tappedNearPill(_ tap: UITapGestureRecognizer) {
        if let id = pill(near: tap.location(in: self)) { onTap(id) }
    }

    /// Like keyboard keys, pills take taps around them, and the nearest one wins. The food text keeps its own taps.
    private func pill(near point: CGPoint) -> EntryPill.ID? {
        pillViews.filter { id, view in
            guard let model = pillModels[id], model.content.isTappable else { return false }
            let left = view.frame.minX - min(Self.hitLeading, max(0, model.room))
            return point.x >= left && abs(point.y - view.frame.midY) <= max(Self.hitHeight, view.frame.height) / 2
        }
        .min { abs($0.value.frame.midY - point.y) < abs($1.value.frame.midY - point.y) }?.key
    }

    private func isOnPill(_ point: CGPoint) -> Bool { pillViews.values.contains { $0.frame.contains(point) } }

    /// A tap on or near a pill must not move the cursor or open the keyboard.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        let point = gesture.location(in: self)
        if gesture is UITapGestureRecognizer, isOnPill(point) || pill(near: point) != nil { return false }
        return super.gestureRecognizerShouldBegin(gesture)
    }
}
