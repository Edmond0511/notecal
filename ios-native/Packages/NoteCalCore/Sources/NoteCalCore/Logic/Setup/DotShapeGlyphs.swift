import Foundation

struct SetupGlyphs: Decodable, Sendable {
    struct Digit: Decodable, Sendable {
        let advance: Double
        let area: Double
        let points: [SIMD2<Double>]

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            advance = try values.decode(Double.self)
            area = try values.decode(Double.self)
            points = SetupGlyphs.points(try values.decode(String.self))
        }
    }

    struct Symbol: Decodable, Sendable {
        let area: Double
        let points: [SIMD2<Double>]

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            area = try values.decode(Double.self)
            points = SetupGlyphs.points(try values.decode(String.self))
        }
    }

    let capHeight: Double
    let digits: [String: Digit]
    let symbols: [Symbol]

    private enum CodingKeys: String, CodingKey {
        case capHeight = "H", digits = "g", symbols = "s"
    }

    static let shared: SetupGlyphs = {
        let url = Bundle.module.url(forResource: "setup-glyphs", withExtension: "json")!
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(SetupGlyphs.self, from: Data(contentsOf: url))
    }()

    /// Each point is two base-36 digits for x, then two for y.
    private static func points(_ text: String) -> [SIMD2<Double>] {
        let digits: [Double] = text.utf8.map { Double($0 < 58 ? $0 - 48 : $0 - 87) }
        return stride(from: 0, to: digits.count, by: 4).map { start in
            let high = SIMD2<Double>(digits[start], digits[start + 2])
            let low = SIMD2<Double>(digits[start + 1], digits[start + 3])
            return high * 36 + low
        }
    }
}
