import Foundation
import os
import Supabase

public enum SyncRowError: Error, Equatable {
    case unknownValue(column: String, value: String)
}

/// Writes an explicit null. Synthesized Codable would omit the key, and an upsert would then keep the old value.
@propertyWrapper
public struct Nullable<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public var wrappedValue: Value?

    public init(wrappedValue: Value?) { self.wrappedValue = wrappedValue }

    public init(from decoder: Decoder) throws { wrappedValue = try Value?(from: decoder) }
    public func encode(to encoder: Encoder) throws { try wrappedValue.encode(to: encoder) }
}

/// Postgres numerics can arrive as strings.
public struct Numeric: Codable, Equatable, Sendable {
    public var value: Double

    public init(_ value: Double) { self.value = value }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        value = try (try? container.decode(String.self)).flatMap(Double.init) ?? container.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

/// A JSONB column held as JSON text and parsed only in `value()`, so one bad row cannot fail a whole pull.
public struct JSONColumn: Codable, Equatable, Sendable {
    private static let logger = Logger(subsystem: "NoteCal", category: "sync")
    private static let encoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    public var text: String

    public init(_ value: some Encodable) throws {
        text = String(decoding: try Self.encoder.encode(value), as: UTF8.self)
    }

    public init(from decoder: Decoder) throws {
        let json = try AnyJSON(from: decoder)
        text = try json.stringValue ?? JSONColumn(json).text
    }

    public func encode(to encoder: Encoder) throws { try text.encode(to: encoder) }

    /// Like RN `safeParseJson`, malformed JSON reads as nil. Valid JSON of the wrong shape throws.
    func decode<T: Decodable>(_ type: T.Type) throws -> T? {
        guard (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)) != nil else {
            Self.logger.error("Malformed JSON column for \(T.self)")
            return nil
        }
        return try NoteCalJSON.decodeLenient(T?.self, from: text) ?? nil
    }
}

func enumValue<T: RawRepresentable<String>>(_ raw: String, _ column: some CodingKey) throws -> T {
    guard let value = T(rawValue: raw) else { throw SyncRowError.unknownValue(column: column.stringValue, value: raw) }
    return value
}
