import Foundation

public enum NoteCalJSON {
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let whole = Date.ISO8601FormatStyle()

    /// Dates match JS `toISOString()`, e.g. `2026-01-15T08:30:00.000Z`.
    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(fractional.format(date))
        }
        return encoder
    }()

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = (try? fractional.parse(string)) ?? (try? whole.parse(string)) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO-8601 date: \(string)")
        }
        return decoder
    }()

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
