import Foundation

// MARK: - Playlist Info

public struct PlaylistInfo: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var name: String
    public var trackCount: Int
    public var artworkUrl: String?
    public var isPlaylist: Bool
    public var id: String?
    public var catalogId: String?
    public var alternateNames: [String]?
    public var url: String?
    public var curatorName: String?
    public var description: String?
    public var isLocal: Bool?
    public var inLibrary: Bool?

    public var stableId: String {
        if let id, !id.isEmpty { return id }
        if let catalogId, !catalogId.isEmpty { return catalogId }
        return "pl:\(name.lowercased())"
    }

    /// True if this playlist is a protected Apple Music / AMR system playlist that cannot be deleted.
    public var isProtectedSystemPlaylist: Bool {
        Self.isProtectedSystemPlaylistName(name)
    }

    public static func isProtectedSystemPlaylistName(_ rawName: String) -> Bool {
        let lower = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let protectedNames: Set<String> = [
            "music", "музыка", "library", "медиатека",
            "favorite songs", "favorites", "favourite songs", "favourites", "любимые песни", "избранное",
            "amr queue", "очередь amr", "amr buffer", "буфер amr",
            "purchased", "покупки", "downloaded", "загружено",
            "recently added", "недавно добавленные", "recently played", "недавно прослушанные"
        ]
        return protectedNames.contains(lower)
    }

    enum CodingKeys: String, CodingKey {
        case name
        case trackCount = "track_count"
        case artworkUrl = "artwork_url"
        case artwork
        case isPlaylist = "is_playlist"
        case id
        case catalogId = "catalog_id"
        case alternateNames = "alternate_names"
        case url
        case curatorName = "curator_name"
        case curator
        case subtitle
        case description
        case isLocal = "is_local"
        case inLibrary = "in_library"
    }

    public init(
        name: String,
        trackCount: Int = 0,
        artworkUrl: String? = nil,
        isPlaylist: Bool = true,
        id: String? = nil,
        catalogId: String? = nil,
        alternateNames: [String]? = nil,
        url: String? = nil,
        curatorName: String? = nil,
        description: String? = nil,
        isLocal: Bool? = nil,
        inLibrary: Bool? = nil
    ) {
        self.name = name
        self.trackCount = trackCount
        self.artworkUrl = artworkUrl
        self.isPlaylist = isPlaylist
        self.id = id
        self.catalogId = catalogId
        self.alternateNames = alternateNames
        self.url = url
        self.curatorName = curatorName
        self.description = description
        self.isLocal = isLocal
        self.inLibrary = inLibrary
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.trackCount = container.decodeFlexibleIntIfPresent(forKey: .trackCount) ?? 0
        self.artworkUrl = (try? container.decodeIfPresent(String.self, forKey: .artworkUrl))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artwork))
        self.isPlaylist = container.decodeFlexibleBoolIfPresent(forKey: .isPlaylist) ?? true
        self.id = container.decodeFlexibleStringIfPresent(forKey: .id)
        self.catalogId = try container.decodeIfPresent(String.self, forKey: .catalogId)
        self.alternateNames = try container.decodeIfPresent([String].self, forKey: .alternateNames)
        self.url = try container.decodeIfPresent(String.self, forKey: .url)
        self.curatorName = (try? container.decodeIfPresent(String.self, forKey: .curatorName))
            ?? (try? container.decodeIfPresent(String.self, forKey: .curator))
            ?? (try? container.decodeIfPresent(String.self, forKey: .subtitle))
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.isLocal = container.decodeFlexibleBoolIfPresent(forKey: .isLocal)
        self.inLibrary = container.decodeFlexibleBoolIfPresent(forKey: .inLibrary)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(trackCount, forKey: .trackCount)
        try container.encodeIfPresent(artworkUrl, forKey: .artworkUrl)
        try container.encode(isPlaylist, forKey: .isPlaylist)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encodeIfPresent(catalogId, forKey: .catalogId)
        try container.encodeIfPresent(alternateNames, forKey: .alternateNames)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encodeIfPresent(curatorName, forKey: .curatorName)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(isLocal, forKey: .isLocal)
        try container.encodeIfPresent(inLibrary, forKey: .inLibrary)
    }
}

// MARK: - Artist Info

public struct ArtistInfo: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var name: String
    public var id: String?
    public var genre: String?
    public var url: String?
    public var trackCount: Int?
    public var albumCount: Int?
    public var artwork: String?

    public var stableId: String {
        if let id, !id.isEmpty { return id }
        return "artist:\(name.lowercased())"
    }

    enum CodingKeys: String, CodingKey {
        case name
        case id
        case genre
        case url
        case trackCount = "track_count"
        case albumCount = "album_count"
        case artwork
        case artworkUrl = "artwork_url"
    }

    public init(
        name: String,
        id: String? = nil,
        genre: String? = nil,
        url: String? = nil,
        trackCount: Int? = nil,
        albumCount: Int? = nil,
        artwork: String? = nil
    ) {
        self.name = name
        self.id = id
        self.genre = genre
        self.url = url
        self.trackCount = trackCount
        self.albumCount = albumCount
        self.artwork = artwork
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.id = try container.decodeIfPresent(String.self, forKey: .id)
        self.genre = try container.decodeIfPresent(String.self, forKey: .genre)
        self.url = try container.decodeIfPresent(String.self, forKey: .url)
        self.trackCount = try container.decodeIfPresent(Int.self, forKey: .trackCount)
        self.albumCount = try container.decodeIfPresent(Int.self, forKey: .albumCount)
        self.artwork = (try? container.decodeIfPresent(String.self, forKey: .artwork))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artworkUrl))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encodeIfPresent(genre, forKey: .genre)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encodeIfPresent(trackCount, forKey: .trackCount)
        try container.encodeIfPresent(albumCount, forKey: .albumCount)
        try container.encodeIfPresent(artwork, forKey: .artwork)
    }
}

// MARK: - Album Info

public struct AlbumInfo: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var artist: String
    public var artwork: String
    public var releaseDate: String?
    public var trackCount: Int?
    public var genre: String?
    public var url: String?
    public var tracks: [TrackInfo]?
    public var inLibrary: Bool?
    public var libraryTrackCount: Int?
    public var catalogTrackCount: Int?
    public var catalogAlbumId: String?
    public var isCompleteInLibrary: Bool?
    public var isLibraryView: Bool?
    public var dateAdded: Double?

    /// Collision-free SwiftUI identity even when local Apple Music library albums omit catalog `id`.
    public var stableId: String {
        if !id.isEmpty { return id }
        if let catalogAlbumId, !catalogAlbumId.isEmpty { return catalogAlbumId }
        return "alb:\(artist.lowercased())::\(name.lowercased())"
    }

    /// Clean 4-digit release year extracted from ISO-8601 (`2024-10-25T12:00:00Z`) or `YYYY-MM-DD` strings.
    public var formattedReleaseYear: String? {
        guard let raw = releaseDate?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw.count >= 4 {
            let prefix4 = String(raw.prefix(4))
            if let yr = Int(prefix4), (1900...2100).contains(yr) {
                return prefix4
            }
        }
        return raw
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case artist
        case artwork
        case artworkUrl = "artwork_url"
        case releaseDate = "release_date"
        case trackCount = "track_count"
        case genre
        case url
        case tracks
        case inLibrary = "in_library"
        case libraryTrackCount = "library_track_count"
        case catalogTrackCount = "catalog_track_count"
        case catalogAlbumId = "catalog_album_id"
        case isCompleteInLibrary = "is_complete_in_library"
        case isLibraryView = "is_library_view"
        case dateAdded = "date_added"
    }

    public init(
        id: String,
        name: String,
        artist: String,
        artwork: String = "",
        releaseDate: String? = nil,
        trackCount: Int? = nil,
        genre: String? = nil,
        url: String? = nil,
        tracks: [TrackInfo]? = nil,
        inLibrary: Bool? = nil,
        libraryTrackCount: Int? = nil,
        catalogTrackCount: Int? = nil,
        catalogAlbumId: String? = nil,
        isCompleteInLibrary: Bool? = nil,
        isLibraryView: Bool? = nil,
        dateAdded: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.artist = artist
        self.artwork = artwork
        self.releaseDate = releaseDate
        self.trackCount = trackCount
        self.genre = genre
        self.url = url
        self.tracks = tracks
        self.inLibrary = inLibrary
        self.libraryTrackCount = libraryTrackCount
        self.catalogTrackCount = catalogTrackCount
        self.catalogAlbumId = catalogAlbumId
        self.isCompleteInLibrary = isCompleteInLibrary
        self.isLibraryView = isLibraryView
        self.dateAdded = dateAdded
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.artist = try container.decodeIfPresent(String.self, forKey: .artist) ?? ""
        self.artwork = (try? container.decodeIfPresent(String.self, forKey: .artwork))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artworkUrl))
            ?? ""
        self.releaseDate = try container.decodeIfPresent(String.self, forKey: .releaseDate)
        self.trackCount = try container.decodeIfPresent(Int.self, forKey: .trackCount)
        self.genre = try container.decodeIfPresent(String.self, forKey: .genre)
        self.url = try container.decodeIfPresent(String.self, forKey: .url)
        self.tracks = try container.decodeIfPresent([TrackInfo].self, forKey: .tracks)
        self.inLibrary = try container.decodeIfPresent(Bool.self, forKey: .inLibrary)
        self.libraryTrackCount = try container.decodeIfPresent(Int.self, forKey: .libraryTrackCount)
        self.catalogTrackCount = try container.decodeIfPresent(Int.self, forKey: .catalogTrackCount)
        self.catalogAlbumId = try container.decodeIfPresent(String.self, forKey: .catalogAlbumId)
        self.isCompleteInLibrary = try container.decodeIfPresent(Bool.self, forKey: .isCompleteInLibrary)
        self.isLibraryView = try container.decodeIfPresent(Bool.self, forKey: .isLibraryView)
        self.dateAdded = try container.decodeIfPresent(Double.self, forKey: .dateAdded)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(artist, forKey: .artist)
        try container.encode(artwork, forKey: .artwork)
        try container.encodeIfPresent(releaseDate, forKey: .releaseDate)
        try container.encodeIfPresent(trackCount, forKey: .trackCount)
        try container.encodeIfPresent(genre, forKey: .genre)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encodeIfPresent(tracks, forKey: .tracks)
        try container.encodeIfPresent(inLibrary, forKey: .inLibrary)
        try container.encodeIfPresent(libraryTrackCount, forKey: .libraryTrackCount)
        try container.encodeIfPresent(catalogTrackCount, forKey: .catalogTrackCount)
        try container.encodeIfPresent(catalogAlbumId, forKey: .catalogAlbumId)
        try container.encodeIfPresent(isCompleteInLibrary, forKey: .isCompleteInLibrary)
        try container.encodeIfPresent(isLibraryView, forKey: .isLibraryView)
        try container.encodeIfPresent(dateAdded, forKey: .dateAdded)
    }
}

// MARK: - Station Info

public struct StationInfo: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var subtitle: String
    public var artwork: String
    public var url: String
    public var isLive: Bool
    public var color: String
    public var isPersonal: Bool?
    public var provider: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case subtitle
        case artwork
        case artworkUrl = "artwork_url"
        case url
        case isLive = "is_live"
        case color
        case isPersonal = "is_personal"
        case provider
    }

    public init(
        id: String,
        name: String,
        subtitle: String = "",
        artwork: String = "",
        url: String = "",
        isLive: Bool = false,
        color: String = "#FA233B",
        isPersonal: Bool? = nil,
        provider: String? = nil
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.artwork = artwork
        self.url = url
        self.isLive = isLive
        self.color = color
        self.isPersonal = isPersonal
        self.provider = provider
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.artwork = (try? container.decodeIfPresent(String.self, forKey: .artwork))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artworkUrl))
            ?? ""
        self.url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        self.isLive = try container.decodeIfPresent(Bool.self, forKey: .isLive) ?? false
        self.color = try container.decodeIfPresent(String.self, forKey: .color) ?? "#FA233B"
        self.isPersonal = try container.decodeIfPresent(Bool.self, forKey: .isPersonal)
        self.provider = try container.decodeIfPresent(String.self, forKey: .provider)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(subtitle, forKey: .subtitle)
        try container.encode(artwork, forKey: .artwork)
        try container.encode(url, forKey: .url)
        try container.encode(isLive, forKey: .isLive)
        try container.encode(color, forKey: .color)
        try container.encodeIfPresent(isPersonal, forKey: .isPersonal)
        try container.encodeIfPresent(provider, forKey: .provider)
    }
}

// MARK: - Playback Queue Info

public struct PlaybackQueueInfo: Codable, Sendable, Equatable {
    public var playlist: String
    public var currentIndex: Int
    public var totalTracks: Int
    public var shuffle: Bool
    public var revision: UInt64
    public var stopAfterCurrent: Bool
    public var upcomingTracks: [TrackInfo]
    public var tracks: [TrackInfo]
    public var historyTracks: [TrackInfo]

    enum CodingKeys: String, CodingKey {
        case playlist
        case currentIndex = "current_index"
        case totalTracks = "total_tracks"
        case shuffle
        case revision
        case stopAfterCurrent = "stop_after_current"
        case upcomingTracks = "upcoming_tracks"
        case tracks
        case historyTracks = "history_tracks"
    }

    public init(
        playlist: String = "",
        currentIndex: Int = 0,
        totalTracks: Int = 0,
        shuffle: Bool = false,
        revision: UInt64 = 0,
        stopAfterCurrent: Bool = false,
        upcomingTracks: [TrackInfo] = [],
        tracks: [TrackInfo] = [],
        historyTracks: [TrackInfo] = []
    ) {
        self.playlist = playlist
        self.currentIndex = currentIndex
        self.totalTracks = totalTracks
        self.shuffle = shuffle
        self.revision = revision
        self.stopAfterCurrent = stopAfterCurrent
        self.upcomingTracks = upcomingTracks
        self.tracks = tracks
        self.historyTracks = historyTracks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.playlist = try container.decodeIfPresent(String.self, forKey: .playlist) ?? ""
        self.currentIndex = try container.decodeIfPresent(Int.self, forKey: .currentIndex) ?? 0
        self.totalTracks = try container.decodeIfPresent(Int.self, forKey: .totalTracks) ?? 0
        self.shuffle = try container.decodeIfPresent(Bool.self, forKey: .shuffle) ?? false
        if let revUInt = try? container.decodeIfPresent(UInt64.self, forKey: .revision) {
            self.revision = revUInt
        } else if let revInt = container.decodeFlexibleIntIfPresent(forKey: .revision), revInt >= 0 {
            self.revision = UInt64(revInt)
        } else {
            self.revision = 0
        }
        self.stopAfterCurrent = container.decodeFlexibleBoolIfPresent(forKey: .stopAfterCurrent) ?? false
        self.upcomingTracks = try container.decodeIfPresent([TrackInfo].self, forKey: .upcomingTracks) ?? []
        self.tracks = try container.decodeIfPresent([TrackInfo].self, forKey: .tracks) ?? []
        self.historyTracks = try container.decodeIfPresent([TrackInfo].self, forKey: .historyTracks) ?? []
    }
}
