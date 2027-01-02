import Foundation

public enum FeedbackEmail {
    public static let address = "support@notecal.app"

    public static func url(appVersion: String, iOSVersion: String, deviceModel: String) -> URL {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = address
        // The mailto standard (RFC 6068) asks for CRLF line breaks.
        let body = ["", "", "", "NoteCal \(appVersion)", "iOS \(iOSVersion)", deviceModel].joined(separator: "\r\n")
        parts.queryItems = [URLQueryItem(name: "subject", value: "NoteCal feedback"), URLQueryItem(name: "body", value: body)]
        return parts.url!
    }
}
