import Foundation
import Security

/// Who we are signed in as. The token is a secret: it lives in the Keychain, never in the
/// notes database, UserDefaults or logs.
struct Credentials: Codable, Equatable {
    var server: URL
    var username: String
    var token: String
}

protocol CredentialStore: AnyObject {
    func load() -> Credentials?
    func save(_ credentials: Credentials) throws
    func clear()
}

/// Stores credentials as one generic-password Keychain item.
final class KeychainCredentialStore: CredentialStore {
    struct KeychainError: Error, LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            (SecCopyErrorMessageString(status, nil) as String?) ?? "Keychain error \(status)"
        }
    }

    private let service: String
    private let account = "sync-account"

    init(service: String = "dev.seal.app") { self.service = service }

    private var identity: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func load() -> Credentials? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        SecItemDelete(identity as CFDictionary)
        var add = identity
        add[kSecValueData as String] = data
        // Available after the first unlock so background sync works on a locked screen.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func clear() { SecItemDelete(identity as CFDictionary) }
}

/// For demo mode and tests: nothing touches the Keychain.
final class MemoryCredentialStore: CredentialStore {
    private var stored: Credentials?
    func load() -> Credentials? { stored }
    func save(_ credentials: Credentials) throws { stored = credentials }
    func clear() { stored = nil }
}
