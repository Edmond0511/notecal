import Foundation

public enum NoteCalConfigError: Error, Equatable {
    case missingKey(String)
    case invalidURL(String)
}

public struct NoteCalConfig: Equatable, Sendable {
    public let supabaseURL: URL
    public let supabaseAnonKey: String
    public let revenueCatKey: String
    public let googleIOSClientID: String
    public let googleWebClientID: String
}

extension NoteCalConfig {
    public init(bundle: Bundle = .main) throws {
        // An unset xcconfig variable expands to an empty string, so empty counts as missing.
        func value(_ key: String) throws -> String {
            guard let value = bundle.object(forInfoDictionaryKey: key) as? String, !value.isEmpty else {
                throw NoteCalConfigError.missingKey(key)
            }
            return value
        }
        let urlString = try value("SUPABASE_URL")
        // xcconfig treats `//` as a comment, which silently leaves just "https:".
        guard let url = URL(string: urlString), url.host() != nil else { throw NoteCalConfigError.invalidURL(urlString) }
        self.init(
            supabaseURL: url,
            supabaseAnonKey: try value("SUPABASE_ANON_KEY"),
            revenueCatKey: try value("REVENUECAT_IOS_KEY"),
            googleIOSClientID: try value("GOOGLE_IOS_CLIENT_ID"),
            googleWebClientID: try value("GOOGLE_WEB_CLIENT_ID")
        )
    }
}
