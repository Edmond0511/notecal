import Foundation
import Security
import Testing
@testable import NoteCalKit

@Suite struct MigrationKeychainTests {
    private static let services = ["app:no-auth", "app"]
    private static let keyPrefix = "notecal.tests."

    // The macOS Keychain drops `Data` accounts, so every item of a service collides whatever its key.
    @Test(.serialized, arguments: services) func readsExpoSecureStoreItems(service: String) throws {
        try Self.deleteLeftovers()
        let key = Self.keyPrefix + UUID().uuidString
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service,
                                      kSecAttrGeneric: Data(key.utf8), kSecAttrAccount: Data(key.utf8)]
        defer { SecItemDelete(query as CFDictionary) }
        #expect(try ExpoSecureStoreReader().value(forKey: key) == nil)
        #expect(SecItemAdd(query.merging([kSecValueData: Data("v".utf8)]) { $1 } as CFDictionary, nil) == errSecSuccess)
        #expect(try ExpoSecureStoreReader().value(forKey: key) == Data("v".utf8))
    }

    /// A killed run never reaches its `defer`. The generic attribute is stored, so it identifies our items.
    private static func deleteLeftovers() throws {
        for service in services {
            let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
            var result: CFTypeRef?
            let all = query.merging([kSecMatchLimit: kSecMatchLimitAll, kSecReturnAttributes: true]) { $1 }
            let status = SecItemCopyMatching(all as CFDictionary, &result)
            if status == errSecItemNotFound { continue }
            try #require(status == errSecSuccess)
            for item in try #require(result as? [[CFString: Any]]) {
                guard let generic = item[kSecAttrGeneric] as? Data, generic.starts(with: Data(keyPrefix.utf8)) else { continue }
                #expect(SecItemDelete(query.merging([kSecAttrGeneric: generic]) { $1 } as CFDictionary) == errSecSuccess)
            }
        }
    }
}
