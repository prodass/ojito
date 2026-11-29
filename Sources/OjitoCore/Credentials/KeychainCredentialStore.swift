import Foundation
import Security

public enum KeychainError: Error, Hashable, Sendable {
    case unexpectedStatus(OSStatus)
    case undecodableSecret
}

public struct KeychainCredentialStore: CredentialStore {
    public let service: String

    public init(service: String = AppIdentity.keychainService) {
        self.service = service
    }

    public func set(_ secret: String, for key: CredentialKey) throws {
        let value: [CFString: Any] = [
            kSecValueData: Data(secret.utf8),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemUpdate(query(for: key) as CFDictionary, value as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            let item = query(for: key).merging(value) { $1 }
            try check(SecItemAdd(item as CFDictionary, nil))
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func get(_ key: CredentialKey) throws -> String? {
        var search = query(for: key)
        search[kSecReturnData] = true
        search[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data, let secret = String(data: data, encoding: .utf8) else {
            throw KeychainError.undecodableSecret
        }
        return secret
    }

    public func delete(_ key: CredentialKey) throws {
        let status = SecItemDelete(query(for: key) as CFDictionary)
        if status == errSecItemNotFound { return }
        try check(status)
    }

    private func query(for key: CredentialKey) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key.account,
        ]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
    }
}
