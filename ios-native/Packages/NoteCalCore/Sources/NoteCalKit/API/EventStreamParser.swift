struct EventStreamParser {
    struct Event: Equatable {
        var name: String
        var data: String
    }

    private var line: [UInt8] = []
    private var endedWithCR = false
    private var name = ""
    private var data: [String] = []

    /// Returns an event when `byte` ends the blank line that completes it.
    mutating func append(_ byte: UInt8) -> Event? {
        defer { endedWithCR = byte == UInt8(ascii: "\r") }
        switch byte {
        case UInt8(ascii: "\n") where endedWithCR: return nil
        case UInt8(ascii: "\n"), UInt8(ascii: "\r"): return endLine()
        default:
            line.append(byte)
            return nil
        }
    }

    private mutating func endLine() -> Event? {
        defer { line.removeAll(keepingCapacity: true) }
        guard !line.isEmpty else {
            defer { (name, data) = ("", []) }
            return data.isEmpty ? nil : Event(name: name, data: data.joined(separator: "\n"))
        }
        let parts = line.split(separator: UInt8(ascii: ":"), maxSplits: 1, omittingEmptySubsequences: false)
        var value = parts.count > 1 ? parts[1] : []
        if value.first == UInt8(ascii: " ") { value.removeFirst() }
        switch String(decoding: parts[0], as: UTF8.self) {
        case "event": name = String(decoding: value, as: UTF8.self)
        case "data": data.append(String(decoding: value, as: UTF8.self))
        default: break
        }
        return nil
    }
}
