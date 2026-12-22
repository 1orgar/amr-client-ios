import Foundation

/// Minimal Sendable abstraction over defaults persistence so tests never touch shared UserDefaults.
public protocol KeyValuePersistence: Sendable {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
}

/// Thread-safe `UserDefaults` wrapper conforming to `Sendable`.
public final class UserDefaultsPersistence: KeyValuePersistence, @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func data(forKey key: String) -> Data? {
        defaults.data(forKey: key)
    }

    public func set(_ data: Data?, forKey key: String) {
        if let data {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    public func string(forKey key: String) -> String? {
        defaults.string(forKey: key)
    }

    public func set(_ value: String?, forKey key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

/// Ephemeral in-memory key-value backend for unit tests.
public final class InMemoryKeyValuePersistence: KeyValuePersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var dataMap: [String: Data] = [:]
    private var stringMap: [String: String] = [:]

    public init() {}

    public func data(forKey key: String) -> Data? {
        lock.withLock { dataMap[key] }
    }

    public func set(_ data: Data?, forKey key: String) {
        lock.withLock { dataMap[key] = data }
    }

    public func string(forKey key: String) -> String? {
        lock.withLock { stringMap[key] }
    }

    public func set(_ value: String?, forKey key: String) {
        lock.withLock { stringMap[key] = value }
    }
}

/// Saved Mac server endpoint profile used for direct/Bonjour LAN reconnection and QR invites.
public struct HostProfile: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var displayName: String
    public var host: String
    public var port: Int
    public var resolvedIP: String?
    public var mDNSHostname: String?
    public var lastConnectedAt: Date?
    public var serverVersion: String?
    public var isTLS: Bool

    public init(
        id: String = UUID().uuidString.lowercased(),
        displayName: String,
        host: String,
        port: Int = 8080,
        resolvedIP: String? = nil,
        mDNSHostname: String? = nil,
        lastConnectedAt: Date? = nil,
        serverVersion: String? = nil,
        isTLS: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.host = host
        self.port = port
        self.resolvedIP = resolvedIP
        self.mDNSHostname = mDNSHostname
        self.lastConnectedAt = lastConnectedAt
        self.serverVersion = serverVersion
        self.isTLS = isTLS
    }

    /// Prefers the resolved LAN IP when available so HTTP/WS `Host:` headers pass AMRMac validation.
    public var effectiveHost: String {
        if let resolvedIP, !resolvedIP.isEmpty {
            return resolvedIP
        }
        return host
    }

    public var formattedHostForURL: String {
        let target = effectiveHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if target.contains(":") {
            let stripped = target.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let escaped = stripped.contains("%25")
                ? stripped
                : stripped.replacingOccurrences(of: "%", with: "%25")
            return "[\(escaped)]"
        }
        return target
    }

    public var webSocketURL: URL? {
        let scheme = isTLS ? "wss" : "ws"
        return URL(string: "\(scheme)://\(formattedHostForURL):\(port)/")
    }

    public var httpBaseURL: URL? {
        let scheme = isTLS ? "https" : "http"
        return URL(string: "\(scheme)://\(formattedHostForURL):\(port)")
    }
}

/// Actor managing saved Mac servers and the active host selection across app launches.
public actor HostProfileStore {
    private static let profilesKey = "amr.host_profiles.v1"
    private static let activeHostIdKey = "amr.last_active_host_id.v1"
    private static let lockScreenControlsKey = "amr.prefer_lock_screen_controls.v1"
    private static let hardwareVolumeControlsKey = "amr.prefer_hardware_volume_controls.v1"

    private let persistence: any KeyValuePersistence
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(persistence: any KeyValuePersistence = UserDefaultsPersistence()) {
        self.persistence = persistence
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public static func inMemory() -> HostProfileStore {
        HostProfileStore(persistence: InMemoryKeyValuePersistence())
    }

    public func loadProfiles() -> [HostProfile] {
        guard let data = persistence.data(forKey: Self.profilesKey),
              let decoded = try? decoder.decode([HostProfile].self, from: data) else {
            return []
        }
        return decoded
    }

    /// Inserts or updates a profile, deduplicating by ID, `(host, port)`, or `mDNSHostname`
    /// while preserving the existing profile ID so Keychain `device_secret` remains linked.
    @discardableResult
    public func upsert(_ incoming: HostProfile) -> HostProfile {
        var profiles = loadProfiles()
        var merged = incoming

        let normalizeMDNS: (String?) -> String? = { raw in
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ".")),
                  !trimmed.isEmpty else {
                return nil
            }
            return trimmed
        }
        let incomingMDNS = normalizeMDNS(incoming.mDNSHostname)
        merged.mDNSHostname = incomingMDNS

        if let index = profiles.firstIndex(where: { existing in
            if existing.id == incoming.id { return true }
            if existing.port == incoming.port && existing.host.caseInsensitiveCompare(incoming.host) == .orderedSame {
                return true
            }
            if let mdns = normalizeMDNS(existing.mDNSHostname),
               let newMdns = incomingMDNS,
               mdns.caseInsensitiveCompare(newMdns) == .orderedSame {
                return true
            }
            return false
        }) {
            let existing = profiles[index]
            merged.id = existing.id
            if merged.resolvedIP == nil, existing.host.caseInsensitiveCompare(incoming.host) == .orderedSame {
                merged.resolvedIP = existing.resolvedIP
            }
            if merged.mDNSHostname == nil {
                merged.mDNSHostname = normalizeMDNS(existing.mDNSHostname)
            }
            if merged.lastConnectedAt == nil {
                merged.lastConnectedAt = existing.lastConnectedAt
            }
            if merged.serverVersion == nil {
                merged.serverVersion = existing.serverVersion
            }
            profiles[index] = merged
        } else {
            profiles.insert(merged, at: 0)
        }

        saveProfiles(profiles)
        return merged
    }

    public func remove(id: String) {
        var profiles = loadProfiles()
        profiles.removeAll { $0.id == id }
        saveProfiles(profiles)
        if lastActiveHostId() == id {
            setLastActiveHostId(profiles.first?.id)
        }
    }

    public func lastActiveHostId() -> String? {
        persistence.string(forKey: Self.activeHostIdKey)
    }

    public func setLastActiveHostId(_ id: String?) {
        persistence.set(id, forKey: Self.activeHostIdKey)
    }

    public func activeProfile() -> HostProfile? {
        let profiles = loadProfiles()
        if let activeId = lastActiveHostId(),
           let matched = profiles.first(where: { $0.id == activeId }) {
            return matched
        }
        return nil
    }

    public func preferLockScreenControls() -> Bool {
        guard let raw = persistence.string(forKey: Self.lockScreenControlsKey) else {
            return true
        }
        return raw != "false" && raw != "0"
    }

    public func setPreferLockScreenControls(_ enabled: Bool) {
        persistence.set(enabled ? "true" : "false", forKey: Self.lockScreenControlsKey)
    }

    public func preferHardwareVolumeControls() -> Bool {
        guard let raw = persistence.string(forKey: Self.hardwareVolumeControlsKey) else {
            return false
        }
        return raw == "true" || raw == "1"
    }

    public func setPreferHardwareVolumeControls(_ enabled: Bool) {
        persistence.set(enabled ? "true" : "false", forKey: Self.hardwareVolumeControlsKey)
    }

    private func saveProfiles(_ profiles: [HostProfile]) {
        if let data = try? encoder.encode(profiles) {
            persistence.set(data, forKey: Self.profilesKey)
        }
    }
}
