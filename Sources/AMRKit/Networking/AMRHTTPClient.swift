import Foundation

/// Strips AMR device authentication headers when a LAN endpoint (e.g. `/api/artwork/search`)
/// responds with a cross-origin `302 Found` redirect to an external CDN such as `mzstatic.com`.
private final class AMRHTTPRedirectSanitizerDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let originalURL = task.originalRequest?.url,
              let targetURL = request.url else {
            completionHandler(request)
            return
        }
        let sameOrigin = Self.isSameOrigin(originalURL, targetURL)
        if sameOrigin {
            completionHandler(request)
            return
        }
        var sanitized = request
        sanitized.setValue(nil, forHTTPHeaderField: "X-AMR-Device-ID")
        sanitized.setValue(nil, forHTTPHeaderField: "X-AMR-Device-Secret")
        completionHandler(sanitized)
    }

    static func isSameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        let lhsScheme = lhs.scheme?.lowercased() ?? ""
        let rhsScheme = rhs.scheme?.lowercased() ?? ""
        let lhsHost = lhs.host?.lowercased() ?? ""
        let rhsHost = rhs.host?.lowercased() ?? ""
        let lhsPort = lhs.port ?? (lhsScheme == "https" ? 443 : 80)
        let rhsPort = rhs.port ?? (rhsScheme == "https" ? 443 : 80)
        return lhsScheme == rhsScheme && lhsHost == rhsHost && lhsPort == rhsPort
    }
}

/// Authenticated HTTP client for AMRMac REST endpoints (`/api/media`, `/api/status`, `/api/artwork*`, `/api/booklet/*`, `/api/room-measurement/analyze`).
public actor AMRHTTPClient {
    public static let shared = AMRHTTPClient()

    private let session: URLSession
    private let fastControlSession: URLSession
    private let ownsSessions: Bool
    private let redirectDelegate = AMRHTTPRedirectSanitizerDelegate()

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
            self.fastControlSession = session
            self.ownsSessions = false
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 45
            config.networkServiceType = .responsiveData
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config, delegate: redirectDelegate, delegateQueue: nil)

            let fastConfig = URLSessionConfiguration.ephemeral
            fastConfig.timeoutIntervalForRequest = 2.0
            fastConfig.timeoutIntervalForResource = 3.5
            fastConfig.networkServiceType = .responsiveData
            fastConfig.waitsForConnectivity = false
            self.fastControlSession = URLSession(configuration: fastConfig, delegate: redirectDelegate, delegateQueue: nil)
            self.ownsSessions = true
        }
    }

    deinit {
        if ownsSessions {
            session.invalidateAndCancel()
            fastControlSession.invalidateAndCancel()
        }
    }

    public nonisolated func buildURL(base: URL, pathAndQuery: String) -> URL? {
        let trimmed = pathAndQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed) ?? Self.percentEncodedURL(from: trimmed)
        }
        let normalizedPath = trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
        let combined = base.absoluteString.trimmingSuffix("/") + normalizedPath
        return URL(string: combined) ?? Self.percentEncodedURL(from: combined)
    }

    public nonisolated static func authHeaders(deviceId: String?, deviceSecret: String?) -> [String: String] {
        var headers: [String: String] = [:]
        if let deviceId, !deviceId.isEmpty {
            headers["X-AMR-Device-ID"] = deviceId
        }
        if let deviceSecret, !deviceSecret.isEmpty {
            headers["X-AMR-Device-Secret"] = deviceSecret
        }
        return headers
    }

    private nonisolated static func percentEncodedURL(from raw: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.insert(charactersIn: "#%[]")
        guard let encoded = raw.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: encoded)
    }

    public func fetchData(
        profile: HostProfile,
        pathAndQuery: String,
        deviceId: String?,
        deviceSecret: String?
    ) async throws -> Data {
        guard let baseURL = profile.httpBaseURL,
              let url = buildURL(base: baseURL, pathAndQuery: pathAndQuery) else {
            throw AMRTransportError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if AMRHTTPRedirectSanitizerDelegate.isSameOrigin(baseURL, url) {
            for (key, value) in Self.authHeaders(deviceId: deviceId, deviceSecret: deviceSecret) {
                request.setValue(value, forHTTPHeaderField: key)
            }
        }

        return try await execute(request: request, actionLabel: pathAndQuery, using: session)
    }

    public func postData(
        profile: HostProfile,
        pathAndQuery: String,
        contentType: String,
        additionalHeaders: [String: String] = [:],
        body: Data,
        deviceId: String?,
        deviceSecret: String?
    ) async throws -> Data {
        guard let baseURL = profile.httpBaseURL,
              let url = buildURL(base: baseURL, pathAndQuery: pathAndQuery) else {
            throw AMRTransportError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        for (key, value) in additionalHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if AMRHTTPRedirectSanitizerDelegate.isSameOrigin(baseURL, url) {
            for (key, value) in Self.authHeaders(deviceId: deviceId, deviceSecret: deviceSecret) {
                request.setValue(value, forHTTPHeaderField: key)
            }
        }

        return try await execute(request: request, actionLabel: pathAndQuery, using: session)
    }

    /// Stateless sub-15ms LAN transport fast-path (`POST /api/media`) immune to sleeping/half-open WebSockets.
    @discardableResult
    public func postMediaCommand(
        profile: HostProfile,
        endpoint: String,
        params: [String: AnyCodable] = [:],
        deviceId: String?,
        deviceSecret: String?
    ) async throws -> Data {
        guard let baseURL = profile.httpBaseURL,
              let url = buildURL(base: baseURL, pathAndQuery: "/api/media") else {
            throw AMRTransportError.invalidURL
        }

        var payload: [String: AnyCodable] = ["endpoint": .string(endpoint)]
        if !params.isEmpty {
            payload["params"] = .dictionary(params)
        }
        let body = try JSONEncoder().encode(payload)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = 2.0
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        for (key, value) in Self.authHeaders(deviceId: deviceId, deviceSecret: deviceSecret) {
            request.setValue(value, forHTTPHeaderField: key)
        }

        return try await execute(request: request, actionLabel: endpoint, using: fastControlSession)
    }

    /// Stateless fast `GET /api/status` snapshot used after Lock Screen / background intents.
    public func fetchPlayerStatus(
        profile: HostProfile,
        deviceId: String?,
        deviceSecret: String?
    ) async throws -> PlayerStatus {
        guard let baseURL = profile.httpBaseURL,
              let url = buildURL(base: baseURL, pathAndQuery: "/api/status") else {
            throw AMRTransportError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 1.8
        for (key, value) in Self.authHeaders(deviceId: deviceId, deviceSecret: deviceSecret) {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let data = try await execute(request: request, actionLabel: "/api/status", using: fastControlSession)
        return try JSONDecoder().decode(PlayerStatus.self, from: data)
    }

    private func execute(request: URLRequest, actionLabel: String, using urlSession: URLSession) async throws -> Data {
        let (data, response) = try await urlSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AMRTransportError.invalidResponse(
                AMRLocalization.string("http.err.non_http", en: "Unexpected response protocol", ru: "Неожиданный протокол ответа")
            )
        }
        let parsedServerMessage: String? = {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let err = (obj["error"] as? String) ?? (obj["message"] as? String),
               !err.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return err
            }
            return nil
        }()
        if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
            throw AMRTransportError.unauthorized(parsedServerMessage ?? "HTTP \(httpResponse.statusCode)")
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw AMRTransportError.serverError(
                action: actionLabel,
                message: parsedServerMessage ?? "HTTP \(httpResponse.statusCode)"
            )
        }
        return data
    }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
