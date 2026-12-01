import Foundation
import Security

/// Abstraction over secure key-value persistence so tests can substitute an in-memory store.
public protocol SecretBackingStore: Sendable {
    func readData(account: String) throws -> Data?
    func writeData(_ data: Data, account: String) throws
    func delete(account: String) throws
}

/// Errors surfaced by `KeychainIdentityStore`.
public enum KeychainStoreError: Error, LocalizedError, Sendable {
    case unexpectedStatus(OSStatus)
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain operation failed with OSStatus \(status)"
        case .encodingFailed:
            return "Failed to encode secret payload as UTF-8"
        }
    }
}

/// Production Keychain backend backed by Apple `Security.framework`.
public struct SystemKeychainBackingStore: SecretBackingStore {
    public let service: String

    public init(service: String = "org.ksholokhov.amr.ios.identity") {
        self.service = service
    }

    public func readData(account: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainStoreError.unexpectedStatus(status)
        }
        return result as? Data
    }

    public func writeData(_ data: Data, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw KeychainStoreError.unexpectedStatus(updateStatus)
        }

        var addQuery = query
        for (key, value) in attributes {
            addQuery[key] = value
        }
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainStoreError.unexpectedStatus(addStatus)
        }
    }

    public func delete(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainStoreError.unexpectedStatus(status)
        }
    }
}

/// Thread-safe in-memory secret store for unit tests and App Store Demo Mode isolation.
public final class InMemorySecretStore: SecretBackingStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]

    public init() {}

    public func readData(account: String) throws -> Data? {
        lock.withLock { storage[account] }
    }

    public func writeData(_ data: Data, account: String) throws {
        lock.withLock { storage[account] = data }
    }

    public func delete(account: String) throws {
        _ = lock.withLock { storage.removeValue(forKey: account) }
    }
}

/// Persistent client identity (`device_id` + per-host `device_secret`) stored in Keychain.
public actor KeychainIdentityStore {
    private static let deviceIdAccount = "amr.client.device_id"
    private static let hostSecretPrefix = "amr.host.secret."
    private static let deviceNameAccount = "amr.client.device_name"

    private let backend: any SecretBackingStore

    public init(backend: any SecretBackingStore = SystemKeychainBackingStore()) {
        self.backend = backend
    }

    public static func inMemory() -> KeychainIdentityStore {
        KeychainIdentityStore(backend: InMemorySecretStore())
    }

    /// Returns a stable per-install UUID (`device_id`) creating and persisting it on first call.
    public func deviceId() throws -> String {
        if let existing = try readString(account: Self.deviceIdAccount), !existing.isEmpty {
            return existing
        }
        let generated = UUID().uuidString.lowercased()
        try writeString(generated, account: Self.deviceIdAccount)
        return generated
    }

    public func deviceSecret(for hostId: String) throws -> String? {
        try readString(account: Self.hostSecretPrefix + hostId)
    }

    public func setDeviceSecret(_ secret: String, for hostId: String) throws {
        try writeString(secret, account: Self.hostSecretPrefix + hostId)
    }

    public func removeDeviceSecret(for hostId: String) throws {
        try backend.delete(account: Self.hostSecretPrefix + hostId)
    }

    public func customDeviceName() throws -> String? {
        try readString(account: Self.deviceNameAccount)
    }

    public func setCustomDeviceName(_ name: String?) throws {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            try backend.delete(account: Self.deviceNameAccount)
        } else {
            try writeString(trimmed, account: Self.deviceNameAccount)
        }
    }

    private func readString(account: String) throws -> String? {
        guard let data = try backend.readData(account: account) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func writeString(_ value: String, account: String) throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainStoreError.encodingFailed
        }
        try backend.writeData(data, account: account)
    }
}
