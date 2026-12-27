import Foundation

/// What was heard so far: words that will not change, then words that still may.
public struct DictationText: Equatable, Sendable {
    public private(set) var settled = ""
    public private(set) var fresh = ""

    public init() {}

    public mutating func add(_ text: String, isFinal: Bool) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        fresh = isFinal ? "" : words
        if isFinal { settled = [settled, words].filter { !$0.isEmpty }.joined(separator: " ") }
    }

    /// One note line: single spaces, no line breaks, no closing full stop. Nil when nothing was heard.
    public var line: String? {
        var line = "\(settled) \(fresh)".split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while line.hasSuffix(".") || line.hasSuffix(" ") { line.removeLast() }
        return line.isEmpty ? nil : line
    }
}
