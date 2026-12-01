import Foundation

/// Parsed QR code or deep-link invitation targeting either a local AMRMac instance
/// or a future E2EE Cloud Relay endpoint.
public struct ParsedQRInvite: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case lanDirect
        case cloudRelay
    }

    public var kind: Kind
    public var host: String
    public var port: Int
    public var isTLS: Bool
    public var inviteToken: String?
    public var displayName: String?
    public var relayServerId: String?
    public var relayPublicKey: String?

    public init(
        kind: Kind,
        host: String,
        port: Int = 8080,
        isTLS: Bool = false,
        inviteToken: String? = nil,
        displayName: String? = nil,
        relayServerId: String? = nil,
        relayPublicKey: String? = nil
    ) {
        self.kind = kind
        self.host = host
        self.port = port
        self.isTLS = isTLS
        self.inviteToken = inviteToken
        self.displayName = displayName
        self.relayServerId = relayServerId
        self.relayPublicKey = relayPublicKey
    }

    public func toHostProfile() -> HostProfile {
        HostProfile(
            displayName: displayName ?? host,
            host: host,
            port: port,
            resolvedIP: Self.isIPAddressLiteral(host) ? host : nil,
            mDNSHostname: host.lowercased().hasSuffix(".local") ? host : nil,
            isTLS: isTLS
        )
    }

    static func isIPAddressLiteral(_ value: String) -> Bool {
        var addr4 = in_addr()
        if inet_pton(AF_INET, value, &addr4) == 1 {
            return true
        }
        var addr6 = in6_addr()
        let stripped = value.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if inet_pton(AF_INET6, stripped, &addr6) == 1 {
            return true
        }
        return false
    }
}

/// Errors produced when parsing a scanned QR string or pasted URL.
public enum QRInviteParseError: Error, LocalizedError, Sendable, Equatable {
    case emptyInput
    case invalidAddress
    case unsupportedScheme(String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return AMRLocalization.string(
                "qr.error.empty",
                en: "The QR code or address is empty.",
                ru: "QR-код или адрес пустой."
            )
        case .invalidAddress:
            return AMRLocalization.string(
                "qr.error.invalid_address",
                en: "Could not recognize a valid AMR server address.",
                ru: "Не удалось распознать корректный адрес сервера AMR."
            )
        case .unsupportedScheme(let scheme):
            return AMRLocalization.format(
                "qr.error.unsupported_scheme",
                en: "Unsupported link scheme: %@",
                ru: "Неподдерживаемая схема ссылки: %@",
                scheme
            )
        }
    }
}

/// Parses LAN QR codes (`http://ip:port/?invite=...`), deep links (`amr://connect?...`),
/// bare IP/hostname strings, and future Cloud Relay invite URLs (`#s=...&i=...&k=...`).
public enum QRInviteParser {
    /// Returns `true` when the raw input string contains an explicit port (e.g. `192.168.1.5:9090`, `[fe80::1]:9090`, or `http://host:9090`).
    public static func hasExplicitPort(in rawInput: String) -> Bool {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("://"), let comp = URLComponents(string: trimmed) {
            if comp.port != nil { return true }
            if comp.queryItems?.first(where: { $0.name == "port" })?.value != nil { return true }
            return false
        }
        if !trimmed.hasPrefix("[") && ParsedQRInvite.isIPAddressLiteral(trimmed) {
            return false
        }
        return URLComponents(string: "http://\(trimmed)")?.port != nil
    }

    public static func parse(_ rawInput: String) throws -> ParsedQRInvite {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw QRInviteParseError.emptyInput
        }

        // Check if string has an explicit scheme (e.g. http://, https://, ws://, wss://, amr://)
        if trimmed.contains("://"), let components = URLComponents(string: trimmed) {
            return try parseURLComponents(components)
        }

        // Handle bare host[:port] without scheme (e.g. "192.168.1.42", "192.168.1.42:8080", "mac.local:8080", "fe80::1")
        let normalizedHost = (!trimmed.hasPrefix("[") && ParsedQRInvite.isIPAddressLiteral(trimmed) && trimmed.contains(":"))
            ? "[\(trimmed)]"
            : trimmed
        let normalizedString = "http://\(normalizedHost)"
        guard let components = URLComponents(string: normalizedString) else {
            throw QRInviteParseError.invalidAddress
        }
        return try parseURLComponents(components, allowDefaultHTTPPort: 8080)
    }

    private static func parseURLComponents(
        _ components: URLComponents,
        allowDefaultHTTPPort: Int = 8080
    ) throws -> ParsedQRInvite {
        let scheme = (components.scheme ?? "http").lowercased()
        let allowedSchemes: Set<String> = ["http", "https", "ws", "wss", "amr"]
        guard allowedSchemes.contains(scheme) else {
            throw QRInviteParseError.unsupportedScheme(scheme)
        }

        // Check future E2EE Cloud Relay fragment (#s=<server_id>&i=<invite>&k=<pub>)
        if let fragment = components.fragment, !fragment.isEmpty {
            let fragmentParams = parseQueryString(fragment)
            if let serverId = fragmentParams["s"], !serverId.isEmpty {
                let host = components.host ?? "remote.amraudio.app"
                let port = components.port ?? (scheme == "http" || scheme == "ws" ? 80 : 443)
                return ParsedQRInvite(
                    kind: .cloudRelay,
                    host: host,
                    port: port,
                    isTLS: true,
                    inviteToken: fragmentParams["i"] ?? queryValue("invite", in: components),
                    displayName: queryValue("name", in: components),
                    relayServerId: serverId,
                    relayPublicKey: fragmentParams["k"]
                )
            }
        }

        if scheme == "amr" {
            let queryHost = queryValue("host", in: components)
            let resolvedHost = queryHost ?? ((components.host != "connect" && components.host != "relay") ? components.host : nil)
            guard let host = resolvedHost, !host.isEmpty else {
                throw QRInviteParseError.invalidAddress
            }
            let port = queryValue("port", in: components).flatMap(Int.init) ?? components.port ?? 8080
            let tls = queryValue("tls", in: components) == "1" || queryValue("tls", in: components) == "true"
            return ParsedQRInvite(
                kind: .lanDirect,
                host: host,
                port: port,
                isTLS: tls,
                inviteToken: queryValue("invite", in: components) ?? queryValue("token", in: components),
                displayName: queryValue("name", in: components)
            )
        }

        guard let host = components.host, !host.isEmpty else {
            throw QRInviteParseError.invalidAddress
        }

        let isTLS = (scheme == "https" || scheme == "wss")
        let defaultPort = isTLS ? 443 : allowDefaultHTTPPort
        let port = components.port ?? defaultPort
        let invite = queryValue("invite", in: components) ?? queryValue("token", in: components)
        let name = queryValue("name", in: components)

        return ParsedQRInvite(
            kind: .lanDirect,
            host: host,
            port: port,
            isTLS: isTLS,
            inviteToken: invite,
            displayName: name
        )
    }

    private static func queryValue(_ key: String, in components: URLComponents) -> String? {
        components.queryItems?.first(where: { $0.name == key })?.value
    }

    private static func parseQueryString(_ query: String) -> [String: String] {
        var fake = URLComponents()
        fake.percentEncodedQuery = query
        var result: [String: String] = [:]
        for item in fake.queryItems ?? [] {
            if let value = item.value {
                result[item.name] = value
            }
        }
        return result
    }
}
