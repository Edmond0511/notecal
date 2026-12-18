import Foundation

public enum NumberFormat {
    public struct Water: Equatable, Sendable {
        public let value: String
        public let unit: WaterUnits.WaterUnit
    }

    public static func truncateNumber(_ value: Double, maxDigits: Int = 5) -> String {
        guard value.isFinite else { return "0" }
        let rounded = jsRound(value)
        let abs = Swift.abs(rounded)
        let str = jsString(rounded)
        if str.count <= maxDigits { return str }
        let sign = rounded < 0 ? "-" : ""
        for (limit, suffix) in [(1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "k")] where abs >= limit {
            let scaled = abs / limit
            let body = scaled >= 100 ? jsString(jsRound(scaled)) : jsString(Double(toFixed(scaled, 1))!)
            return sign + body + suffix
        }
        return String(str.prefix(maxDigits))
    }

    public static func formatWater(_ ml: Double) -> Water {
        guard ml.isFinite, ml >= 0 else { return Water(value: "0", unit: .ml) }
        if ml < 1000 { return Water(value: jsString(jsRound(ml)), unit: .ml) }
        let rounded = jsRound(ml / 1000 * 10) / 10
        let value = rounded == rounded.rounded() ? jsString(rounded) : toFixed(rounded, 1)
        return Water(value: value, unit: .L)
    }

    /// JS `Math.round`: halves round toward positive infinity.
    public static func jsRound(_ x: Double) -> Double {
        guard x.isFinite else { return x }
        let floor = x.rounded(.down)
        return x - floor >= 0.5 ? floor + 1 : floor
    }

    /// JS `Number.prototype.toFixed` for |x| < 1e21.
    public static func toFixed(_ x: Double, _ digits: Int) -> String {
        // printf rounds exact ties to even; JS rounds them away from zero, so nudge ties outward.
        let exact = String(format: "%.*f", digits + 30, x)
        let tail = exact.split(separator: ".").last.map { $0.dropFirst(digits) } ?? ""
        let isTie = tail.first == "5" && tail.dropFirst().allSatisfy { $0 == "0" }
        let target = isTie ? (x < 0 ? x.nextDown : x.nextUp) : x
        return String(format: "%.*f", digits, target)
    }

    /// JS `String(number)`. Swift's description has the same shortest round-trip digits, laid out differently.
    public static func jsString(_ x: Double) -> String {
        if x.isNaN { return "NaN" }
        if x.isInfinite { return x < 0 ? "-Infinity" : "Infinity" }
        if x == 0 { return "0" }
        let sign = x < 0 ? "-" : ""
        let parts = Swift.abs(x).description.split(separator: "e")
        let mantissa = parts[0]
        var exponent = parts.count > 1 ? Int(parts[1])! : 0
        exponent += mantissa.firstIndex(of: ".").map { mantissa.distance(from: mantissa.startIndex, to: $0) } ?? mantissa.count
        var digits = Array(mantissa.filter { $0 != "." })
        while digits.first == "0" { digits.removeFirst(); exponent -= 1 }
        while digits.last == "0" { digits.removeLast() }
        let k = digits.count
        let n = exponent
        let s = String(digits)
        if k <= n && n <= 21 { return sign + s + String(repeating: "0", count: n - k) }
        if 0 < n && n <= 21 { return sign + String(digits[..<n]) + "." + String(digits[n...]) }
        if -6 < n && n <= 0 { return sign + "0." + String(repeating: "0", count: -n) + s }
        let e = n - 1
        let head = k == 1 ? s : String(digits[0]) + "." + String(digits[1...])
        return sign + head + "e" + (e < 0 ? "-" : "+") + String(Swift.abs(e))
    }
}
