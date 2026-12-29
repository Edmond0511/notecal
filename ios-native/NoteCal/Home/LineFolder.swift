import NoteCalKit
import SwiftUI

/// Shows a short name over a line that needs more than one row, or only the food over a row that starts with filler words.
/// The line's own text stays in the note, hidden, so saving, copying and matching entries never see the name.
@MainActor final class LineFolder {
    private final class Fold {
        let model: FoldedLineModel
        let overlay: UIView
        let hiddenHeight: Double
        var isFolded: Bool
        var isMoving: Bool

        init(model: FoldedLineModel, overlay: UIView, hiddenHeight: Double, isMoving: Bool) {
            (self.model, self.overlay, self.hiddenHeight, self.isMoving) = (model, overlay, hiddenHeight, isMoving)
            isFolded = true
        }
    }

    private static let entryID = NSAttributedString.Key("foldedEntry")
    /// The calories finish changing before their line folds.
    private static let resultPause = 0.45
    private static let typingPause = 1.0

    var isEditing = false {
        didSet {
            cursorMoved()
            if !isEditing { foldSoon() }
        }
    }

    private unowned let view: UITextView
    private var pills: [EntryPill] = []
    private var folds: [EntryPill.ID: Fold] = [:]
    /// Lines that were finished before they came on screen fold without animation.
    private var foldAtOnce: Set<EntryPill.ID> = []
    private var editedAt = -Double.infinity
    private var width = 0.0
    private var waiting: Task<Void, Never>?
    private var displayLink: CADisplayLink?

    private var storage: NSTextStorage { view.textStorage }
    private var rowHeight: Double { UIFont.preferredFont(forTextStyle: .body).lineHeight + NoteTextView.lineSpacing }

    init(view: UITextView) {
        self.view = view
        view.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { [weak self] (_: UITextView, _) in self?.refold() }
    }

    func show(_ newPills: [EntryPill], isFirst: (EntryPill.ID) -> Bool) {
        pills = newPills
        for (id, fold) in folds {
            let pill = newPills.first { $0.id == id }
            if range(of: id) == nil || ![pill?.name, pill?.withoutFiller].contains(fold.model.name) {
                remove(id)
                if pill?.canFold == true { foldAtOnce.insert(id) }
            }
        }
        foldAtOnce.formUnion(newPills.filter { $0.canFold && isFirst($0.id) }.map(\.id))
        if newPills.contains(where: { $0.canFold && folds[$0.id] == nil }) { foldSoon() }
    }

    func textEdited() {
        editedAt = CACurrentMediaTime()
        // Typing needs the real text in place, not a line that is still opening.
        for (id, fold) in folds where !fold.isFolded { remove(id) }
        foldSoon()
    }

    func cursorMoved() {
        // UIKit copies these from the character before the cursor, which may be hidden.
        view.typingAttributes = NoteTextView.attributes
        guard isEditing else { return }
        for id in folds.keys where isAtCursor(range(of: id)) { open(id) }
        foldSoon()
    }

    /// Runs inside the text view's layout, before the pills are placed.
    func layout() {
        if width != view.textContainer.size.width {
            width = view.textContainer.size.width
            refold()
        }
        let ids = foldAtOnce
        foldAtOnce = []
        for pill in pills where ids.contains(pill.id) { fold(pill, animated: false) }
        // Rows below a fold keep their old place until the text is laid out again.
        if let layout = view.textLayoutManager { layout.ensureLayout(for: layout.documentRange) }
        for (id, fold) in folds {
            guard let range = range(of: id), let start = view.position(from: view.beginningOfDocument, offset: range.location) else { continue }
            let top = view.caretRect(for: start).midY - (rowHeight - NoteTextView.lineSpacing) / 2
            fold.overlay.frame = CGRect(x: view.textContainerInset.left, y: top, width: width, height: rowHeight + fold.hiddenHeight)
        }
    }

    func nameEnd(of id: EntryPill.ID) -> Double? {
        folds[id].map { view.textContainerInset.left + Self.width(of: $0.model.name) }
    }

    private func foldSoon() {
        waiting?.cancel()
        let pause = max(Self.resultPause, editedAt + Self.typingPause - CACurrentMediaTime())
        waiting = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(pause)) } catch { return }
            guard let self else { return }
            // Changing the text would end an unfinished character of a keyboard such as Pinyin.
            if self.view.markedTextRange != nil { return self.foldSoon() }
            for pill in self.pills { self.fold(pill, animated: true) }
        }
    }

    private func refold() {
        for id in folds.keys {
            remove(id)
            foldAtOnce.insert(id)
        }
        view.setNeedsLayout()
    }

    private func fold(_ pill: EntryPill, animated: Bool) {
        guard pill.canFold, folds[pill.id] == nil, width > 0, pill.offset <= storage.length else { return }
        let range = textRange(ofLineAt: pill.offset)
        guard !(isEditing && isAtCursor(range)) else { return }
        let line = NSAttributedString(string: storage.attributedSubstring(from: range).string, attributes: NoteTextView.attributes)
        let size = line.boundingRect(with: CGSize(width: width, height: .infinity), options: .usesLineFragmentOrigin, context: nil)
        let rows = Int((size.height / rowHeight).rounded())
        guard let name = rows > 1 ? pill.name : pill.withoutFiller, Self.width(of: name) <= width else { return }

        let model = FoldedLineModel(name: name, rowHeight: rowHeight, motion: animated ? .folding(0) : .folding(FoldMotion.foldTime))
        model.rows = animated ? images(of: line, rows: rows) : []
        let overlay = UIHostingConfiguration { FoldedLineView(model: model) }.margins(.all, 0).makeContentView()
        overlay.isUserInteractionEnabled = false
        view.addSubview(overlay)
        folds[pill.id] = Fold(model: model, overlay: overlay, hiddenHeight: Double(rows - 1) * rowHeight, isMoving: animated)
        hide(range, of: pill.id, extraHeight: animated ? Double(rows - 1) * rowHeight : 0)
        if animated { startMoving() }
    }

    private func open(_ id: EntryPill.ID) {
        guard let fold = folds[id], fold.isFolded, let range = range(of: id) else { return }
        let line = NSAttributedString(string: storage.attributedSubstring(from: range).string, attributes: NoteTextView.attributes)
        fold.model.rows = images(of: line, rows: Int((fold.hiddenHeight / rowHeight).rounded()) + 1)
        (fold.isFolded, fold.isMoving, fold.model.motion) = (false, true, .opening(0))
        view.tintColor = .clear
        startMoving()
    }

    private func remove(_ id: EntryPill.ID) {
        guard let fold = folds.removeValue(forKey: id) else { return }
        fold.overlay.removeFromSuperview()
        if folds.values.allSatisfy(\.isFolded) { view.tintColor = nil }
        guard let range = range(of: id) else { return }
        storage.setAttributes(NoteTextView.attributes, range: (storage.string as NSString).paragraphRange(for: range))
        if !fold.isFolded, isEditing, view.selectedRange.length == 0, isAtCursor(range) {
            view.selectedRange = NSRange(location: range.upperBound, length: 0)
        }
    }

    // MARK: Moving the lines below

    private func startMoving() {
        guard displayLink == nil else { return }
        displayLink = CADisplayLink(target: LinkTarget(self), selector: #selector(LinkTarget.tick))
        displayLink?.add(to: .main, forMode: .common)
    }

    fileprivate func move(by seconds: Double) {
        for (id, fold) in folds where fold.isMoving {
            guard let range = range(of: id) else { continue }
            let motion = fold.model.motion.advanced(by: seconds)
            fold.model.motion = motion
            hide(range, of: id, extraHeight: fold.hiddenHeight * motion.openHeight(isReduced: UIAccessibility.isReduceMotionEnabled))
            guard motion.isDone else { continue }
            fold.isMoving = false
            if fold.isFolded { fold.model.rows = [] } else { remove(id) }
        }
        view.setNeedsLayout()
        if !folds.values.contains(where: \.isMoving) {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    // MARK: Text

    /// Keeps the line on one row. `extraHeight` holds the lines below it away.
    private func hide(_ range: NSRange, of id: EntryPill.ID, extraHeight: Double) {
        let style = NSMutableParagraphStyle()
        (style.lineSpacing, style.lineBreakMode, style.paragraphSpacing) = (NoteTextView.lineSpacing, .byClipping, extraHeight)
        storage.beginEditing()
        storage.addAttribute(.paragraphStyle, value: style, range: (storage.string as NSString).paragraphRange(for: range))
        storage.addAttributes([.foregroundColor: UIColor.clear, Self.entryID: id], range: range)
        storage.endEditing()
    }

    private func range(of id: EntryPill.ID) -> NSRange? {
        var found: NSRange?
        storage.enumerateAttribute(Self.entryID, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            guard value as? String == id else { return }
            (found, stop.pointee) = (range, true)
        }
        return found
    }

    private func textRange(ofLineAt offset: Int) -> NSRange {
        var (start, end) = (0, 0)
        (storage.string as NSString).getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: offset, length: 0))
        return NSRange(location: start, length: end - start)
    }

    private func isAtCursor(_ range: NSRange?) -> Bool {
        guard let range else { return false }
        return view.selectedRange.location <= range.upperBound && view.selectedRange.upperBound >= range.location
    }

    private func images(of line: NSAttributedString, rows: Int) -> [UIImage] {
        let size = CGSize(width: width, height: rowHeight)
        return (0..<rows).map { row in
            UIGraphicsImageRenderer(size: size, format: UIGraphicsImageRendererFormat(for: view.traitCollection)).image { _ in
                view.traitCollection.performAsCurrent {
                    line.draw(in: CGRect(x: 0, y: -Double(row) * rowHeight, width: width, height: Double(rows + 1) * rowHeight))
                }
            }
        }
    }

    private static func width(of name: String) -> Double {
        NSAttributedString(string: name, attributes: NoteTextView.attributes).size().width.rounded(.up)
    }
}

private extension EntryPill {
    var canFold: Bool { name != nil || withoutFiller != nil }
}

/// A display link keeps its target alive.
@MainActor private final class LinkTarget: NSObject {
    private weak var folder: LineFolder?

    init(_ folder: LineFolder) { self.folder = folder }

    @objc func tick(_ link: CADisplayLink) {
        // A late frame moves one short step, so a busy moment never skips part of the fade.
        if let folder { folder.move(by: min(link.targetTimestamp - link.timestamp, 1 / 30)) } else { link.invalidate() }
    }
}
