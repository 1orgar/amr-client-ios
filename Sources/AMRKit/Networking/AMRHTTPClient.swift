import Foundation

/// Authenticated HTTP client for AMRMac REST endpoints (`/api/artwork*`, `/api/booklet/*`, `/api/status`, `/api/media`).
public actor AMRHTTPClient {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 30
            self.session = URLSession(configuration: config)
        }
    }

    public func buildURL(base: URL, pathAndQuery: String) -> URL? {
        let trimmed = pathAndQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        let normalizedPath = trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
        return URL(string: base.absoluteString.trimmingSuffix("/") + normalizedPath)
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
        if let deviceId, !deviceId.isEmpty {
            request.setValue(deviceId, forHTTPHeaderField: "X-AMR-Device-ID")
        }
        if let deviceSecret, !deviceSecret.isEmpty {
            request.setValue(deviceSecret, forHTTPHeaderField: "X-AMR-Device-Secret")
        }

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AMRTransportError.invalidResponse("Non-HTTP response")
        }
        if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
            throw AMRTransportError.unauthorized("HTTP \(httpResponse.statusCode)")
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw AMRTransportError.serverError(
                action: pathAndQuery,
                message: "HTTP \(httpResponse.statusCode)"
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
