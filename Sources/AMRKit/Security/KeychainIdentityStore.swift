import Foundation
import Security

/// Abstraction over secure key-value persistence so tests can substitute an in-memory store.
public protocol SecretBackingStore: Sendable {
    func readData(account: String) throws -> Data?
    func writeData(_ data: Data, account: String) throws
    func delete(account: String) throws
    func allEntries(withPrefix prefix: String) throws -> [(account: String, data: Data)]
}

/// Errors surfaced by `KeychainIdentityStore`.
public enum KeychainStoreError: Error, LocalizedError, Sendable {
    case unexpectedStatus(OSStatus)
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return AMRLocalization.format(
                "keychain.err.status",
                en: "Keychain error (OSStatus %d).",
                ru: "Ошибка связки ключей (OSStatus %d).",
                Int(status)
            )
        case .encodingFailed:
            return AMRLocalization.string(
                "keychain.err.utf8",
                en: "Failed to encode device secret.",
                ru: "Не удалось закодировать ключ устройства."
            )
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

    public func allEntries(withPrefix prefix: String) throws -> [(account: String, data: Data)] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return []
        }
        guard status == errSecSuccess else {
            throw KeychainStoreError.unexpectedStatus(status)
        }
        guard let items = result as? [[String: Any]] else {
            return []
        }
        var matches: [(account: String, data: Data)] = []
        for item in items {
            guard let account = item[kSecAttrAccount as String] as? String,
                  account.hasPrefix(prefix),
                  let data = item[kSecValueData as String] as? Data else {
                continue
            }
            matches.append((account: account, data: data))
        }
        return matches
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

    public func allEntries(withPrefix prefix: String) throws -> [(account: String, data: Data)] {
        lock.withLock {
            storage
                .filter { $0.key.hasPrefix(prefix) }
                .sorted { $0.key < $1.key }
                .map { (account: $0.key, data: $0.value) }
        }
    }
}

/// Persistent client identity (`device_id`, per-host `device_secret`, and reinstall-resilient host profile backup) stored in Keychain.
public actor KeychainIdentityStore {
    private static let deviceIdAccount = "amr.client.device_id"
    private static let hostSecretPrefix = "amr.host.secret."
    private static let endpointSecretPrefix = "amr.host.endpoint."
    private static let profilesBackupAccount = "amr.client.host_profiles_backup.v1"
    private static let deviceNameAccount = "amr.client.device_name"

    private struct HostProfilesBackupPayload: Codable {
        let profiles: [HostProfile]
        let lastActiveHostId: String?
    }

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

    /// Generates, persists, and returns a brand-new `device_id` when a stale identity is spoof-rejected by a Mac server.
    @discardableResult
    public func rotateDeviceId() throws -> String {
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

    public func setDeviceSecret(_ secret: String, for profile: HostProfile) throws {
        let clean = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        try writeString(clean, account: Self.hostSecretPrefix + profile.id)
        for endpointAccount in Self.endpointAccounts(for: profile) {
            try writeString(clean, account: endpointAccount)
        }
    }

    /// Resolves `device_secret` by `profile.id`, normalized `(host/IP/mDNS, port)` endpoints,
    /// or orphaned Keychain host secrets surviving an app delete + reinstall.
    public func resolveDeviceSecret(for profile: HostProfile) throws -> String? {
        if let direct = try deviceSecret(for: profile.id)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !direct.isEmpty {
            return direct
        }

        let endpointKeys = Self.endpointAccounts(for: profile)
        for endpointAccount in endpointKeys {
            if let byEndpoint = try readString(account: endpointAccount)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !byEndpoint.isEmpty {
                try? writeString(byEndpoint, account: Self.hostSecretPrefix + profile.id)
                return byEndpoint
            }
        }

        // Orphan recovery: ONLY if no host backup exists at all (genuine single-Mac app reinstall before backup existed),
        // adopt a single orphaned `amr.host.secret.<oldUUID>` entry without deleting the original Keychain record.
        let existingBackupProfiles = (try? loadHostProfilesBackup()?.profiles) ?? []
        guard existingBackupProfiles.isEmpty else {
            return nil
        }
        let allHostEntries = try backend.allEntries(withPrefix: Self.hostSecretPrefix)
        var distinctOrphanSecrets: [String] = []
        for entry in allHostEntries {
            guard let secret = String(data: entry.data, encoding: .utf8)?
                      .trimmingCharacters(in: .whitespacesAndNewlines),
                  !secret.isEmpty else {
                continue
            }
            if !distinctOrphanSecrets.contains(secret) {
                distinctOrphanSecrets.append(secret)
            }
        }

        if distinctOrphanSecrets.count == 1, let migratedSecret = distinctOrphanSecrets.first {
            try? writeString(migratedSecret, account: Self.hostSecretPrefix + profile.id)
            for endpointAccount in endpointKeys {
                try? writeString(migratedSecret, account: endpointAccount)
            }
            return migratedSecret
        }

        return nil
    }

    public func removeDeviceSecret(for hostId: String) throws {
        try backend.delete(account: Self.hostSecretPrefix + hostId)
    }

    public func removeDeviceSecrets(for profile: HostProfile) throws {
        try backend.delete(account: Self.hostSecretPrefix + profile.id)
        for endpointAccount in Self.endpointAccounts(for: profile) {
            try backend.delete(account: endpointAccount)
        }
    }

    public func saveHostProfilesBackup(_ profiles: [HostProfile], lastActiveHostId: String?) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = HostProfilesBackupPayload(profiles: profiles, lastActiveHostId: lastActiveHostId)
        let data = try encoder.encode(payload)
        try backend.writeData(data, account: Self.profilesBackupAccount)
    }

    public func loadHostProfilesBackup() throws -> (profiles: [HostProfile], lastActiveHostId: String?)? {
        guard let data = try backend.readData(account: Self.profilesBackupAccount) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(HostProfilesBackupPayload.self, from: data)
        return (profiles: decoded.profiles, lastActiveHostId: decoded.lastActiveHostId)
    }

    private static func endpointAccounts(for profile: HostProfile) -> [String] {
        var keys: [String] = []
        let candidates = [profile.host, profile.resolvedIP, profile.mDNSHostname]
        for raw in candidates {
            guard let trimmed = raw?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                .lowercased(),
                  !trimmed.isEmpty,
                  trimmed != "localhost",
                  trimmed != "127.0.0.1",
                  trimmed != "::1" else {
                continue
            }
            let account = "\(Self.endpointSecretPrefix)\(trimmed):\(profile.port)"
            if !keys.contains(account) {
                keys.append(account)
            }
        }
        return keys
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
