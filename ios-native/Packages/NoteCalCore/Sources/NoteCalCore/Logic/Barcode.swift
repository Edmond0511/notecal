public enum Barcode {
    /// The 12-digit UPC-A of the short code on small packages such as cans. Food databases only know the long one.
    public static func upcA(fromUPCE code: String) -> String? {
        let digits = Array(code)
        guard digits.count == 8, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        let body = String(digits[1...6]), last = digits[6]
        let expanded = switch last {
        case "0", "1", "2": "\(body.prefix(2))\(last)0000\(body.dropFirst(2).prefix(3))"
        case "3": "\(body.prefix(3))00000\(body.dropFirst(3).prefix(2))"
        case "4": "\(body.prefix(4))00000\(body.dropFirst(4).prefix(1))"
        default: "\(body.prefix(5))0000\(last)"
        }
        return "\(digits[0])\(expanded)\(digits[7])"
    }
}
