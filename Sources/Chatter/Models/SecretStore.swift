import Foundation
import Security

/// Secrets such as API keys. They never go in the config file.
@MainActor
protocol SecretStore: AnyObject {
    func secret(_ name: String) -> String?
    func setSecret(_ value: String?, for name: String) throws
}

/// The login Keychain, under Chatter's bundle identifier.
final class KeychainSecretStore: SecretStore {
    private let service = Bundle.main.bundleIdentifier ?? "com.goerwin.Chatter"

    func secret(_ name: String) -> String? {
        var query = baseQuery(name)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    func setSecret(_ value: String?, for name: String) throws {
        SecItemDelete(baseQuery(name) as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var item = baseQuery(name)
        item[kSecValueData as String] = Data(value.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError(status: status)
        }
    }

    private func baseQuery(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: name]
    }
}

struct KeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? { SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)" }
}
