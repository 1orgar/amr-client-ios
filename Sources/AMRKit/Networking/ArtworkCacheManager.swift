import CryptoKit
import Foundation

/// Resolved artwork payload from either bundled assets or downloaded image bytes.
public enum ResolvedArtwork: Sendable, Equatable {
    case bundledAsset(String)
    case imageData(Data)
}

/// Memory + disk cache resolving CDN artwork URLs, AMRMac `/api/artwork*` routes,
/// and bundled station covers (`/assets/stations/*`).
public actor ArtworkCacheManager {
    public static let shared = ArtworkCacheManager()

    private let memoryCache = NSCache<NSString, NSData>()
    private let diskDirectoryURL: URL
    private let urlSession: URLSession
    private var inFlightTasks: [String: Task<ResolvedArtwork, Error>] = [:]

    public init(diskDirectoryURL: URL? = nil) {
        if let diskDirectoryURL {
            self.diskDirectoryURL = diskDirectoryURL
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.diskDirectoryURL = caches.appendingPathComponent("AMRClient/Artwork", isDirectory: true)
        }
        memoryCache.countLimit = 220
        memoryCache.totalCostLimit = 64 * 1024 * 1024

        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 15
        self.urlSession = URLSession(configuration: config)
    }

    /// Resolves `/assets/stations/...` strings immediately to bundled XCAsset names.
    public static func bundledAssetName(for pathOrURL: String) -> String? {
        let lower = pathOrURL.lowercased()
        let assetMap: [(String, String)] = [
            ("personal", "CoverPersonal"),
            ("my_station", "CoverPersonal"),
            ("discovery", "CoverDiscovery"),
            ("apple_music_1", "CoverAppleMusic1"),
            ("am1", "CoverAppleMusic1"),
            ("hits", "CoverHits"),
            ("country", "CoverCountry"),
            ("chill", "CoverChill"),
            ("pop", "CoverPop"),
            ("rock", "CoverRock"),
            ("hip_hop", "CoverHipHop"),
            ("hiphop", "CoverHipHop"),
            ("electronic", "CoverElectronic"),
            ("deep_house", "CoverDeepHouse"),
            ("deephouse", "CoverDeepHouse"),
            ("jazz", "CoverJazz")
        ]

        guard lower.contains("/assets/stations/") || lower.hasPrefix("asset://") || lower.hasPrefix("cover") else {
            return nil
        }

        for (needle, assetName) in assetMap where lower.contains(needle) {
            return assetName
        }
        return "CoverPersonal"
    }

    public func resolveArtwork(
        for pathOrURL: String,
        transport: (any AMRTransportProtocol)? = nil
    ) async throws -> ResolvedArtwork {
        let trimmed = pathOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AMRTransportError.invalidURL
        }

        if let bundled = Self.bundledAssetName(for: trimmed) {
            return .bundledAsset(bundled)
        }

        let key = Self.cacheKey(for: trimmed)
        if let memData = memoryCache.object(forKey: key as NSString) {
            return .imageData(memData as Data)
        }

        if let diskData = readFromDisk(key: key) {
            memoryCache.setObject(diskData as NSData, forKey: key as NSString, cost: diskData.count)
            return .imageData(diskData)
        }

        if let existingTask = inFlightTasks[key] {
            return try await existingTask.value
        }

        let task = Task<ResolvedArtwork, Error> {
            let data: Data
            if trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://") {
                if let url = URL(string: trimmed) {
                    let (downloaded, response) = try await urlSession.data(from: url)
                    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        throw AMRTransportError.serverError(action: "artwork", message: "HTTP \(http.statusCode)")
                    }
                    data = downloaded
                } else {
                    throw AMRTransportError.invalidURL
                }
            } else {
                guard let transport else {
                    throw AMRTransportError.notConnected
                }
                data = try await transport.fetchHTTPData(pathAndQuery: trimmed)
            }

            return .imageData(data)
        }

        inFlightTasks[key] = task
        defer { inFlightTasks.removeValue(forKey: key) }

        let resolved = try await task.value
        if case .imageData(let bytes) = resolved, !bytes.isEmpty {
            memoryCache.setObject(bytes as NSData, forKey: key as NSString, cost: bytes.count)
            writeToDisk(bytes, key: key)
        }
        return resolved
    }

    public func clearCache() {
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: diskDirectoryURL)
    }

    private func readFromDisk(key: String) -> Data? {
        let fileURL = diskDirectoryURL.appendingPathComponent(key, isDirectory: false)
        return try? Data(contentsOf: fileURL)
    }

    private func writeToDisk(_ data: Data, key: String) {
        try? FileManager.default.createDirectory(at: diskDirectoryURL, withIntermediateDirectories: true)
        let fileURL = diskDirectoryURL.appendingPathComponent(key, isDirectory: false)
        try? data.write(to: fileURL, options: .atomic)
    }

    private static func cacheKey(for input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
