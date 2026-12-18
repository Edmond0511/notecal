import Foundation
import Security
import Testing
@testable import NoteCalKit

@Suite struct MigrationKeychainTests {
    @Test(arguments: ["app:no-auth", "app"]) func readsExpoSecureStoreItems(service: String) throws {
        let key = "notecal.tests.\(UUID().uuidString)"
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service,
                                      kSecAttrGeneric: Data(key.utf8), kSecAttrAccount: Data(key.utf8)]
        #expect(try ExpoSecureStoreReader().value(forKey: key) == nil)
        #expect(SecItemAdd(query.merging([kSecValueData: Data("v".utf8)]) { $1 } as CFDictionary, nil) == errSecSuccess)
        defer { SecItemDelete(query as CFDictionary) }
        #expect(try ExpoSecureStoreReader().value(forKey: key) == Data("v".utf8))
    }
}
