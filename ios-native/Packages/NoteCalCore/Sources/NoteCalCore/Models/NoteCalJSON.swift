import Foundation

public enum NoteCalJSON {
    private static let wholeSeconds = Date.ISO8601FormatStyle()

    /// Dates match JS `toISOString()`, e.g. `2026-01-15T08:30:00.000Z`.
    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(string(from: date))
        }
        return encoder
    }()

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = date(from: string) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO-8601 date: \(string)")
        }
        return decoder
    }()

    // Foundation's fractional-second style truncates, so milliseconds are handled as integers here.
    private static func string(from date: Date) -> String {
        let totalMs = Int((date.timeIntervalSince1970 * 1000).rounded())
        let ms = (totalMs % 1000 + 1000) % 1000
        let seconds = Date(timeIntervalSince1970: Double((totalMs - ms) / 1000))
        return wholeSeconds.format(seconds).dropLast() + String(format: ".%03dZ", ms)
    }

    /// Digits past the millisecond are dropped, like JS `new Date(string)`.
    private static func date(from string: String) -> Date? {
        guard let dot = string.firstIndex(of: ".") else { return try? wholeSeconds.parse(string) }
        let digits = string[string.index(after: dot)...].prefix { $0.isASCII && $0.isNumber }
        guard let ms = Int(digits.prefix(3).padding(toLength: 3, withPad: "0", startingAt: 0)), !digits.isEmpty,
              let seconds = try? wholeSeconds.parse(String(string[..<dot]) + string[digits.endIndex...])
        else { return nil }
        return Date(timeIntervalSince1970: Double(Int(seconds.timeIntervalSince1970) * 1000 + ms) / 1000)
    }

    /// RN writes JSONB columns as `JSON.stringify(x)`, so a value may arrive as a JSON string or already decoded.
    public static func decodeLenient<T: Decodable>(_ type: T.Type, from value: Any?) throws -> T? {
        guard let value, !(value is NSNull) else { return nil }
        let data = if let string = value as? String {
            Data(string.utf8)
        } else {
            try JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)
        }
        return try decoder.decode(T.self, from: data)
    }
}
