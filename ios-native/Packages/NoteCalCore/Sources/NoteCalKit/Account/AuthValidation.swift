import Foundation

public struct ValidationResult: Equatable, Sendable {
    public let valid: Bool
    public var message: String?
}

extension PrecheckResult {
    public var oauthRedirectProvider: AuthProvider? {
        guard exists else { return nil }
        return [.google, .apple].first(where: providers.contains)
    }
}

public enum AuthValidation {
    public static func validatePassword(_ password: String) -> ValidationResult {
        // UTF-16 count matches JS string length.
        password.utf16.count < 8 ? ValidationResult(valid: false, message: "At least 8 characters.") : ValidationResult(valid: true)
    }

    public static func validateEmail(_ email: String) -> ValidationResult {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return ValidationResult(valid: false) }
        if !trimmed.contains("@") { return ValidationResult(valid: false, message: "Looks like that email is missing an @.") }
        if trimmed.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]+/) == nil { return ValidationResult(valid: false, message: "Enter a valid email.") }
        return ValidationResult(valid: true)
    }

    public static func normalizeEmail(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func deriveDisplayName(_ email: String) -> String {
        let local = normalizeEmail(email).prefix { $0 != "@" }.prefix { $0 != "+" }
        let cleaned = local.split { "._-".contains($0) || $0.isWhitespace }.joined(separator: " ")
        if cleaned.isEmpty { return "There" }
        // JS `\b\w` is ASCII-only, so a letter after an accented one is also capitalized.
        var name = "", previousIsWord = false
        for scalar in cleaned.unicodeScalars {
            let isWord = scalar.isASCII && scalar.properties.isAlphabetic || ("0"..."9").contains(scalar)
            name += isWord && !previousIsWord ? scalar.properties.uppercaseMapping : String(scalar)
            previousIsWord = isWord
        }
        return name
    }

    public static func maskEmail(_ email: String) -> String {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = trimmed.firstIndex(of: "@"), at > trimmed.startIndex else { return trimmed }
        let local = trimmed[..<at]
        return local.prefix(1) + String(repeating: "*", count: max(local.count - 1, 1)) + trimmed[at...]
    }
}
