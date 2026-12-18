import Foundation
import Security

public protocol RNKeychainReading: Sendable {
    func value(forKey key: String) throws -> Data?
}

/// Reads items exactly where expo-secure-store 15 writes them.
public struct ExpoSecureStoreReader: RNKeychainReading {
    public init() {}

    public func value(forKey key: String) throws -> Data? {
        // "app" is the suffix-free service older expo-secure-store versions used.
        for service in ["app:no-auth", "app"] {
            let query: [CFString: Any] = [
                kSecClass: kSecClassGenericPassword, kSecAttrService: service,
                kSecAttrAccount: Data(key.utf8), kSecReturnData: true,
            ]
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecItemNotFound { continue }
            guard status == errSecSuccess else { throw KeychainError(status: status) }
            return result as? Data
        }
        return nil
    }
}
