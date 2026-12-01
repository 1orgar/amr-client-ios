import Foundation

/// Per-host cached catalog snapshot allowing instant UI hydration upon reconnect.
public struct CachedLibrarySnapshot: Codable, Sendable, Equatable {
    public var updatedAt: Date
    public var playlists: [PlaylistInfo]
    public var artists: [ArtistInfo]
    public var albums: [AlbumInfo]
    public var songs: [TrackInfo]
    public var recentTracks: [TrackInfo]
    public var recentAlbums: [AlbumInfo]
    public var explore: ExploreFeedResponse?
    public var stations: [StationInfo]

    public init(
        updatedAt: Date = Date(),
        playlists: [PlaylistInfo] = [],
        artists: [ArtistInfo] = [],
        albums: [AlbumInfo] = [],
        songs: [TrackInfo] = [],
        recentTracks: [TrackInfo] = [],
        recentAlbums: [AlbumInfo] = [],
        explore: ExploreFeedResponse? = nil,
        stations: [StationInfo] = []
    ) {
        self.updatedAt = updatedAt
        self.playlists = playlists
        self.artists = artists
        self.albums = albums
        self.songs = songs
        self.recentTracks = recentTracks
        self.recentAlbums = recentAlbums
        self.explore = explore
        self.stations = stations
    }
}

/// Atomic per-host JSON disk store for library, playlists, stations, and explore feed data.
public actor LibraryCacheStore {
    private let baseDirectoryURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectoryURL: URL? = nil) {
        if let baseDirectoryURL {
            self.baseDirectoryURL = baseDirectoryURL
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.baseDirectoryURL = caches.appendingPathComponent("AMRClient/LibraryCache", isDirectory: true)
        }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public func loadSnapshot(for hostId: String) -> CachedLibrarySnapshot? {
        let url = snapshotURL(for: hostId)
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? decoder.decode(CachedLibrarySnapshot.self, from: data)
    }

    public func saveSnapshot(_ snapshot: CachedLibrarySnapshot, for hostId: String) throws {
        let dir = hostDirectoryURL(for: hostId)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var dated = snapshot
        dated.updatedAt = Date()
        let data = try encoder.encode(dated)
        try data.write(to: snapshotURL(for: hostId), options: .atomic)
    }

    public func clearSnapshot(for hostId: String) throws {
        let dir = hostDirectoryURL(for: hostId)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }

    private func hostDirectoryURL(for hostId: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let sanitized = hostId.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "_" }
            .reduce(into: "") { $0.append($1) }
        let folderName = sanitized.isEmpty ? "default" : sanitized
        return baseDirectoryURL.appendingPathComponent(folderName, isDirectory: true)
    }

    private func snapshotURL(for hostId: String) -> URL {
        hostDirectoryURL(for: hostId).appendingPathComponent("snapshot.json", isDirectory: false)
    }
}
