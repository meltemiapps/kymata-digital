// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Security

/// Secrets live only in this device's keychain: never synchronised, never included in backups to other devices.
public struct KeychainStore: Sendable {
    public enum Failure: Error, Equatable { case status(OSStatus), badData }
    let service: String
    public init(service: String) { self.service = service }

    private func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    public func set(_ value: String, for account: String) throws {
        guard !value.isEmpty else { return try delete(account) }
        let attributes: [CFString: Any] = [kSecValueData: Data(value.utf8),
                                           kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query(account) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(account).merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure.status(status) }
    }

    public func get(_ account: String) throws -> String? {
        var q = query(account)
        q[kSecReturnData] = true
        q[kSecMatchLimit] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure.status(status) }
        guard let data = out as? Data, let s = String(data: data, encoding: .utf8) else { throw Failure.badData }
        return s
    }

    public func delete(_ account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.status(status) }
    }
}
