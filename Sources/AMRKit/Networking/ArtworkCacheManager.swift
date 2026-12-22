import CryptoKit
import Foundation

/// Resolved artwork payload from either bundled assets or downloaded image bytes.
public enum ResolvedArtwork: Sendable, Equatable {
    case bundledAsset(String)
    case imageData(Data)
}

/// Memory + disk cache resolving CDN artwork URLs, AMRMac `/api/artwork*` routes,
/// inline `data:image/*;base64,...` payloads, and bundled station covers (`/assets/stations/*`).
public actor ArtworkCacheManager {
    public static let shared = ArtworkCacheManager()

    private let memoryCache = NSCache<NSString, NSData>()
    private let diskDirectoryURL: URL
    private let urlSession: URLSession
    private var inFlightTasks: [String: Task<ResolvedArtwork, Error>] = [:]
    private var cacheGeneration: UInt64 = 0
    private var writesSinceSizeCheck: Int = 39
    private let maxDiskCacheBytes: Int = 128 * 1024 * 1024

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
            ("favorites", "CoverPersonal"),
            ("discovery", "CoverDiscovery"),
            ("new_music", "CoverDiscovery"),
            ("friends", "CoverDiscovery"),
            ("apple_music_1", "CoverAppleMusic1"),
            ("am1", "CoverAppleMusic1"),
            ("heavy", "CoverHits"),
            ("get_up", "CoverHits"),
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

    private static func isSVGPayload(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        let prefixSlice = data.prefix(256)
        guard let head = String(data: prefixSlice, encoding: .utf8)?.lowercased() else { return false }
        return head.contains("<svg")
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

        if let inlineData = Self.decodeDataURI(trimmed) {
            if Self.isSVGPayload(inlineData) {
                return Self.bundledStationFallback(for: trimmed)
            }
            return .imageData(inlineData)
        }

        let isRemoteAbsolute = trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://")
        let keySource: String
        if isRemoteAbsolute {
            keySource = trimmed
        } else {
            let hostScope = await transport?.activeProfile?.id ?? "local"
            keySource = "\(hostScope)|\(trimmed)"
        }
        let key = Self.cacheKey(for: keySource)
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

        let generation = cacheGeneration
        let task = Task<ResolvedArtwork, Error> {
            let data: Data
            if isRemoteAbsolute {
                if let url = Self.makeSafeURL(from: trimmed) {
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

            // `CGImageSource` / `UIImage` do not rasterize raw SVG XML (e.g. `CoverHeavyRotation.svg`);
            // map SVG station responses cleanly to a bundled raster station cover.
            if Self.isSVGPayload(data) {
                return Self.bundledStationFallback(for: trimmed)
            }

            return .imageData(data)
        }

        inFlightTasks[key] = task
        defer { inFlightTasks.removeValue(forKey: key) }

        let resolved = try await task.value
        if generation == cacheGeneration, case .imageData(let bytes) = resolved, !bytes.isEmpty {
            memoryCache.setObject(bytes as NSData, forKey: key as NSString, cost: bytes.count)
            writeToDisk(bytes, key: key)
        }
        return resolved
    }

    private static func bundledStationFallback(for path: String) -> ResolvedArtwork {
        let low = path.lowercased()
        if low.contains("heavy") || low.contains("повторе") {
            return .bundledAsset("CoverHits")
        }
        if low.contains("discovery") || low.contains("открыт") {
            return .bundledAsset("CoverDiscovery")
        }
        return .bundledAsset("CoverPersonal")
    }

    public func clearCache() {
        cacheGeneration &+= 1
        for task in inFlightTasks.values {
            task.cancel()
        }
        inFlightTasks.removeAll()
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

        writesSinceSizeCheck += 1
        if writesSinceSizeCheck >= 40 {
            writesSinceSizeCheck = 0
            trimDiskDirectoryIfOversized()
        }
    }

    private func trimDiskDirectoryIfOversized() {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: diskDirectoryURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var entries: [(url: URL, size: Int, modified: Date)] = []
        var totalBytes = 0
        for file in files {
            let vals = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = vals?.fileSize ?? 0
            let mod = vals?.contentModificationDate ?? .distantPast
            entries.append((file, size, mod))
            totalBytes += size
        }

        guard totalBytes > maxDiskCacheBytes else { return }
        entries.sort { $0.modified < $1.modified }
        let targetBytes = maxDiskCacheBytes / 2
        for entry in entries {
            try? FileManager.default.removeItem(at: entry.url)
            totalBytes -= entry.size
            if totalBytes <= targetBytes { break }
        }
    }

    private static func decodeDataURI(_ input: String) -> Data? {
        guard input.lowercased().hasPrefix("data:image/"),
              let commaIdx = input.firstIndex(of: ",") else {
            return nil
        }
        let header = input[..<commaIdx].lowercased()
        let payload = String(input[input.index(after: commaIdx)...])
        if header.contains(";base64") {
            return Data(base64Encoded: payload, options: .ignoreUnknownCharacters)
        }
        return payload.removingPercentEncoding?.data(using: .utf8)
    }

    private static func makeSafeURL(from raw: String) -> URL? {
        if let direct = URL(string: raw) {
            return direct
        }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.insert(charactersIn: "#%[]")
        guard let encoded = raw.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: encoded)
    }

    public static func cacheKey(for input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
