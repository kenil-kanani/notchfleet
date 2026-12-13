import Foundation
import NotchFleetKit
import Security

/// Keeps T3 Code sign-ins in the login Keychain, one item per machine.
enum CredentialStore {
    private static let service = "app.notchfleet.NotchFleet.t3-code"

    enum Failure: Error {
        case keychain(OSStatus)
    }

    /// Every saved sign-in. Items that can't be read are skipped.
    static func loadAll() -> [T3Credential] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let items = result as? [[String: Any]]
        else { return [] }

        return items.compactMap { item in
            guard let account = item[kSecAttrAccount as String] as? String else { return nil }
            return load(account: account)
        }
    }

    static func save(_ credential: T3Credential) throws {
        let data = try JSONEncoder().encode(credential)
        let account = credential.address.mcpURL.absoluteString
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let update: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(match as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = match
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "NotchFleet: T3 Code sign-in (\(credential.address.displayName))"
            add[kSecAttrDescription as String] = "T3 Code sign-in"
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
    }

    static func delete(_ credential: T3Credential) {
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: credential.address.mcpURL.absoluteString,
        ]
        SecItemDelete(match as CFDictionary)
    }

    private static func load(account: String) -> T3Credential? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: true,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(T3Credential.self, from: data)
    }
}
