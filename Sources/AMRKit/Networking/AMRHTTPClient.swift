import Foundation

/// Authenticated HTTP client for AMRMac REST endpoints (`/api/artwork*`, `/api/booklet/*`, `/api/room-measurement/analyze`).
public actor AMRHTTPClient {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 45
            self.session = URLSession(configuration: config)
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
        for (key, value) in Self.authHeaders(deviceId: deviceId, deviceSecret: deviceSecret) {
            request.setValue(value, forHTTPHeaderField: key)
        }

        return try await execute(request: request, actionLabel: pathAndQuery)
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
        for (key, value) in Self.authHeaders(deviceId: deviceId, deviceSecret: deviceSecret) {
            request.setValue(value, forHTTPHeaderField: key)
        }
        for (key, value) in additionalHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }

        return try await execute(request: request, actionLabel: pathAndQuery)
    }

    private func execute(request: URLRequest, actionLabel: String) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AMRTransportError.invalidResponse("Non-HTTP response")
        }
        if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
            throw AMRTransportError.unauthorized("HTTP \(httpResponse.statusCode)")
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            let serverMsg: String = {
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let err = (obj["error"] as? String) ?? (obj["message"] as? String),
                   !err.isEmpty {
                    return err
                }
                return "HTTP \(httpResponse.statusCode)"
            }()
            throw AMRTransportError.serverError(
                action: actionLabel,
                message: serverMsg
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
