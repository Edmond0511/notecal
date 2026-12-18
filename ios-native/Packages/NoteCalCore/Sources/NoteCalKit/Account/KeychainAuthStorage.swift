import Foundation
import NoteCalCore
import Security
import Supabase

public struct KeychainError: Error, Equatable {
    public let status: OSStatus
}

public struct KeychainAuthStorage: AuthLocalStorage {
    public static let sessionKey = "notecal-auth-session"
    public static let defaultService = "notecal.auth"

    private let service: String

    public init(service: String = defaultService) {
        self.service = service
    }

    public func store(key: String, value: Data) throws {
        let attributes: [CFString: Any] = [
            kSecValueData: value,
            // Same class as the RN app: refresh tokens must never reach a backup or another device.
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(key) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(key).merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func retrieve(key: String) throws -> Data? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query(key).merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        return result as? Data
    }

    public func remove(key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    private func query(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key]
    }
}

extension SupabaseProvider {
    public static func makeClient(
        config: NoteCalConfig, authStorage: any AuthLocalStorage, session: URLSession = .shared
    ) -> SupabaseClient {
        SupabaseClient(
            supabaseURL: config.supabaseURL,
            supabaseKey: config.supabaseAnonKey,
            options: SupabaseClientOptions(
                db: .init(encoder: NoteCalJSON.encoder, decoder: NoteCalJSON.decoder),
                // Emitting the local session keeps an offline launch with an expired token signed in.
                auth: .init(storage: authStorage, storageKey: KeychainAuthStorage.sessionKey, emitLocalSessionAsInitialSession: true),
                global: .init(session: session)
            )
        )
    }
}
