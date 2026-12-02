import Foundation

// MARK: - Library & Catalog Responses

public struct PlaylistsResponse: Codable, Sendable, Equatable {
    public var playlists: [PlaylistInfo]

    public init(playlists: [PlaylistInfo] = []) {
        self.playlists = playlists
    }
}

public struct PlaylistTracksResponse: Codable, Sendable, Equatable {
    public var playlist: String
    public var id: String?
    public var tracks: [TrackInfo]

    enum CodingKeys: String, CodingKey {
        case playlist
        case name
        case id
        case playlistId = "playlist_id"
        case tracks
    }

    public init(playlist: String = "", id: String? = nil, tracks: [TrackInfo] = []) {
        self.playlist = playlist
        self.id = id
        self.tracks = tracks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.playlist = (try? container.decodeIfPresent(String.self, forKey: .playlist))
            ?? (try? container.decodeIfPresent(String.self, forKey: .name))
            ?? ""
        self.id = container.decodeFlexibleStringIfPresent(forKey: .id)
            ?? container.decodeFlexibleStringIfPresent(forKey: .playlistId)
        self.tracks = try container.decodeIfPresent([TrackInfo].self, forKey: .tracks) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(playlist, forKey: .playlist)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encode(tracks, forKey: .tracks)
    }
}

public struct AlbumDetailEnvelope: Codable, Sendable, Equatable {
    public var album: AlbumInfo?

    public init(album: AlbumInfo? = nil) {
        self.album = album
    }
}

public struct ArtistsResponse: Codable, Sendable, Equatable {
    public var artists: [ArtistInfo]

    public init(artists: [ArtistInfo] = []) {
        self.artists = artists
    }
}

public struct AlbumsResponse: Codable, Sendable, Equatable {
    public var albums: [AlbumInfo]

    public init(albums: [AlbumInfo] = []) {
        self.albums = albums
    }
}

public struct SongsResponse: Codable, Sendable, Equatable {
    public var songs: [TrackInfo]

    public init(songs: [TrackInfo] = []) {
        self.songs = songs
    }
}

public struct LibraryRecentResponse: Codable, Sendable, Equatable {
    public var albums: [AlbumInfo]
    public var songs: [TrackInfo]

    public init(albums: [AlbumInfo] = [], songs: [TrackInfo] = []) {
        self.albums = albums
        self.songs = songs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.albums = try container.decodeIfPresent([AlbumInfo].self, forKey: .albums) ?? []
        self.songs = try container.decodeIfPresent([TrackInfo].self, forKey: .songs) ?? []
    }
}

public struct ArtistLibraryDetailResponse: Codable, Sendable, Equatable {
    public var artist: String
    public var id: String?
    public var artwork: String?
    public var trackCount: Int
    public var albumCount: Int
    public var albums: [AlbumInfo]
    public var songs: [TrackInfo]

    enum CodingKeys: String, CodingKey {
        case artist
        case name
        case id
        case artwork
        case artworkUrl = "artwork_url"
        case trackCount = "track_count"
        case albumCount = "album_count"
        case albums
        case songs
    }

    public init(
        artist: String = "",
        id: String? = nil,
        artwork: String? = nil,
        trackCount: Int = 0,
        albumCount: Int = 0,
        albums: [AlbumInfo] = [],
        songs: [TrackInfo] = []
    ) {
        self.artist = artist
        self.id = id
        self.artwork = artwork
        self.trackCount = trackCount
        self.albumCount = albumCount
        self.albums = albums
        self.songs = songs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.artist = (try? container.decodeIfPresent(String.self, forKey: .artist))
            ?? (try? container.decodeIfPresent(String.self, forKey: .name))
            ?? ""
        self.id = container.decodeFlexibleStringIfPresent(forKey: .id)
        self.artwork = (try? container.decodeIfPresent(String.self, forKey: .artwork))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artworkUrl))
        let decodedAlbums = try container.decodeIfPresent([AlbumInfo].self, forKey: .albums) ?? []
        let decodedSongs = try container.decodeIfPresent([TrackInfo].self, forKey: .songs) ?? []
        self.albums = decodedAlbums
        self.songs = decodedSongs
        self.albumCount = container.decodeFlexibleIntIfPresent(forKey: .albumCount) ?? decodedAlbums.count
        self.trackCount = container.decodeFlexibleIntIfPresent(forKey: .trackCount) ?? decodedSongs.count
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(artist, forKey: .artist)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encodeIfPresent(artwork, forKey: .artwork)
        try container.encode(trackCount, forKey: .trackCount)
        try container.encode(albumCount, forKey: .albumCount)
        try container.encode(albums, forKey: .albums)
        try container.encode(songs, forKey: .songs)
    }
}

public struct StationsResponse: Codable, Sendable, Equatable {
    public var stations: [StationInfo]

    public init(stations: [StationInfo] = []) {
        self.stations = stations
    }
}

public struct SearchResponse: Codable, Sendable, Equatable {
    public var songs: [TrackInfo]
    public var albums: [AlbumInfo]
    public var artists: [ArtistInfo]
    public var playlists: [PlaylistInfo]
    public var requestId: Int?
    public var offset: Int
    public var limit: Int
    public var hasMore: Bool

    enum CodingKeys: String, CodingKey {
        case songs
        case albums
        case artists
        case playlists
        case requestId = "request_id"
        case offset
        case limit
        case hasMore = "has_more"
    }

    public init(
        songs: [TrackInfo] = [],
        albums: [AlbumInfo] = [],
        artists: [ArtistInfo] = [],
        playlists: [PlaylistInfo] = [],
        requestId: Int? = nil,
        offset: Int = 0,
        limit: Int = 25,
        hasMore: Bool = false
    ) {
        self.songs = songs
        self.albums = albums
        self.artists = artists
        self.playlists = playlists
        self.requestId = requestId
        self.offset = offset
        self.limit = limit
        self.hasMore = hasMore
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.songs = try container.decodeIfPresent([TrackInfo].self, forKey: .songs) ?? []
        self.albums = try container.decodeIfPresent([AlbumInfo].self, forKey: .albums) ?? []
        self.artists = try container.decodeIfPresent([ArtistInfo].self, forKey: .artists) ?? []
        self.playlists = try container.decodeIfPresent([PlaylistInfo].self, forKey: .playlists) ?? []
        self.requestId = container.decodeFlexibleIntIfPresent(forKey: .requestId)
        self.offset = container.decodeFlexibleIntIfPresent(forKey: .offset) ?? 0
        self.limit = container.decodeFlexibleIntIfPresent(forKey: .limit) ?? 25
        self.hasMore = container.decodeFlexibleBoolIfPresent(forKey: .hasMore) ?? false
    }
}

// MARK: - Explore & Recommendations

public struct RecommendationResource: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var type: String
    public var name: String
    public var subtitle: String?
    public var artworkUrl: String?
    public var url: String?

    enum CodingKeys: String, CodingKey {
        case id
        case type
        case name
        case subtitle
        case artworkUrl = "artwork_url"
        case artwork
        case url
    }

    public init(
        id: String,
        type: String,
        name: String,
        subtitle: String? = nil,
        artworkUrl: String? = nil,
        url: String? = nil
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.subtitle = subtitle
        self.artworkUrl = artworkUrl
        self.url = url
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.type = try container.decodeIfPresent(String.self, forKey: .type) ?? "albums"
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
        self.artworkUrl = (try? container.decodeIfPresent(String.self, forKey: .artworkUrl))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artwork))
        self.url = try container.decodeIfPresent(String.self, forKey: .url)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(subtitle, forKey: .subtitle)
        try container.encodeIfPresent(artworkUrl, forKey: .artworkUrl)
        try container.encodeIfPresent(url, forKey: .url)
    }
}

public struct PersonalRecommendationGroup: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var contents: [RecommendationResource]

    public init(id: String, title: String, contents: [RecommendationResource] = []) {
        self.id = id
        self.title = title
        self.contents = contents
    }
}

public struct PersonalMixesResponse: Codable, Sendable, Equatable {
    public var mixes: [PlaylistInfo]
    public var stations: [StationInfo]

    public init(mixes: [PlaylistInfo] = [], stations: [StationInfo] = []) {
        self.mixes = mixes
        self.stations = stations
    }
}

public struct ExploreHeroCard: Codable, Sendable, Equatable, Identifiable {
    public var index: Int
    public var title: String
    public var name: String
    public var subtitle: String
    public var tag: String
    public var id: String
    public var type: String
    public var url: String
    public var artwork: String
    public var trackCount: Int?

    enum CodingKeys: String, CodingKey {
        case index
        case title
        case name
        case subtitle
        case sub
        case tag
        case id
        case type
        case url
        case artwork
        case artworkUrl = "artwork_url"
        case trackCount = "track_count"
    }

    public init(
        index: Int,
        title: String,
        name: String? = nil,
        subtitle: String = "",
        tag: String = "",
        id: String = "",
        type: String = "playlist",
        url: String = "",
        artwork: String = "",
        trackCount: Int? = nil
    ) {
        self.index = index
        self.title = title
        self.name = name ?? title
        self.subtitle = subtitle
        self.tag = tag
        self.id = id.isEmpty ? "hero_\(index)" : id
        self.type = type
        self.url = url
        self.artwork = artwork
        self.trackCount = trackCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.index = try container.decodeIfPresent(Int.self, forKey: .index) ?? 0
        let decodedTitle = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        let decodedName = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? decodedTitle
        self.title = decodedTitle.isEmpty ? decodedName : decodedTitle
        self.name = decodedName.isEmpty ? decodedTitle : decodedName
        self.subtitle = (try? container.decodeIfPresent(String.self, forKey: .subtitle))
            ?? (try? container.decodeIfPresent(String.self, forKey: .sub))
            ?? ""
        self.tag = try container.decodeIfPresent(String.self, forKey: .tag) ?? ""
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? "hero_\(self.index)"
        self.type = try container.decodeIfPresent(String.self, forKey: .type) ?? "playlist"
        self.url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        self.artwork = (try? container.decodeIfPresent(String.self, forKey: .artwork))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artworkUrl))
            ?? ""
        self.trackCount = try container.decodeIfPresent(Int.self, forKey: .trackCount)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(index, forKey: .index)
        try container.encode(title, forKey: .title)
        try container.encode(name, forKey: .name)
        try container.encode(subtitle, forKey: .subtitle)
        try container.encode(tag, forKey: .tag)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encode(url, forKey: .url)
        try container.encode(artwork, forKey: .artwork)
        try container.encodeIfPresent(trackCount, forKey: .trackCount)
    }
}

public struct ExploreGenre: Codable, Sendable, Equatable, Identifiable {
    public var id: String { query }
    public var name: String
    public var query: String
    public var color: String

    public init(name: String, query: String, color: String = "") {
        self.name = name
        self.query = query
        self.color = color
    }

    public static var defaultGenres: [ExploreGenre] {
        [
            ExploreGenre(name: AMRLocalization.string("genre.audiophile", en: "Audiophile Reference", ru: "Аудиофилия"), query: "audiophile acoustic reference", color: "#FA233B"),
            ExploreGenre(name: AMRLocalization.string("genre.jazz", en: "Jazz", ru: "Джаз"), query: "modern jazz acoustic", color: "#D97706"),
            ExploreGenre(name: AMRLocalization.string("genre.classical", en: "Classical & Neo-Classical", ru: "Классика и неоклассика"), query: "neoclassical piano strings", color: "#6366F1"),
            ExploreGenre(name: AMRLocalization.string("genre.electronic", en: "Electronic & Ambient", ru: "Электроника и эмбиент"), query: "ambient electronic atmospheric", color: "#0EA5E9"),
            ExploreGenre(name: AMRLocalization.string("genre.rock", en: "Classic & Prog Rock", ru: "Классический и прог-рок"), query: "progressive classic rock", color: "#EC4899"),
            ExploreGenre(name: AMRLocalization.string("genre.soul", en: "Soul & R&B", ru: "Соул и R&B"), query: "neo soul r&b vocals", color: "#8B5CF6"),
            ExploreGenre(name: AMRLocalization.string("genre.soundtracks", en: "Film Scores", ru: "Саундтреки"), query: "cinematic orchestral score", color: "#10B981"),
            ExploreGenre(name: AMRLocalization.string("genre.indie", en: "Indie & Alternative", ru: "Инди и альтернатива"), query: "indie alternative dream pop", color: "#F59E0B")
        ]
    }
}

public struct ExploreFeedResponse: Codable, Sendable, Equatable {
    public var country: String
    public var heroCards: [ExploreHeroCard]
    public var stations: [StationInfo]
    public var hotTracks: [TrackInfo]
    public var topSongs: [TrackInfo]
    public var topAlbums: [AlbumInfo]
    public var newReleases: [AlbumInfo]
    public var recentlyPlayed: [TrackInfo]
    public var heavyRotation: [TrackInfo]
    public var recommendedSimilar: [AlbumInfo]
    public var genres: [ExploreGenre]
    public var personalMixes: [PlaylistInfo]
    public var personalRecommendations: [PersonalRecommendationGroup]

    enum CodingKeys: String, CodingKey {
        case country
        case heroCards = "hero_cards"
        case stations
        case hotTracks = "hot_tracks"
        case topSongs = "top_songs"
        case topAlbums = "top_albums"
        case newReleases = "new_releases"
        case recentlyPlayed = "recently_played"
        case heavyRotation = "heavy_rotation"
        case recommendedSimilar = "recommended_similar"
        case genres
        case personalMixes = "personal_mixes"
        case personalRecommendations = "personal_recommendations"
    }

    public init(
        country: String = "us",
        heroCards: [ExploreHeroCard] = [],
        stations: [StationInfo] = [],
        hotTracks: [TrackInfo] = [],
        topSongs: [TrackInfo] = [],
        topAlbums: [AlbumInfo] = [],
        newReleases: [AlbumInfo] = [],
        recentlyPlayed: [TrackInfo] = [],
        heavyRotation: [TrackInfo] = [],
        recommendedSimilar: [AlbumInfo] = [],
        genres: [ExploreGenre] = [],
        personalMixes: [PlaylistInfo] = [],
        personalRecommendations: [PersonalRecommendationGroup] = []
    ) {
        self.country = country
        self.heroCards = heroCards
        self.stations = stations
        self.hotTracks = hotTracks
        self.topSongs = topSongs
        self.topAlbums = topAlbums
        self.newReleases = newReleases
        self.recentlyPlayed = recentlyPlayed
        self.heavyRotation = heavyRotation
        self.recommendedSimilar = recommendedSimilar
        self.genres = genres
        self.personalMixes = personalMixes
        self.personalRecommendations = personalRecommendations
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.country = try container.decodeIfPresent(String.self, forKey: .country) ?? "us"
        self.heroCards = try container.decodeIfPresent([ExploreHeroCard].self, forKey: .heroCards) ?? []
        self.stations = try container.decodeIfPresent([StationInfo].self, forKey: .stations) ?? []
        self.hotTracks = try container.decodeIfPresent([TrackInfo].self, forKey: .hotTracks) ?? []
        self.topSongs = try container.decodeIfPresent([TrackInfo].self, forKey: .topSongs) ?? []
        self.topAlbums = try container.decodeIfPresent([AlbumInfo].self, forKey: .topAlbums) ?? []
        self.newReleases = try container.decodeIfPresent([AlbumInfo].self, forKey: .newReleases) ?? []
        self.recentlyPlayed = try container.decodeIfPresent([TrackInfo].self, forKey: .recentlyPlayed) ?? []
        self.heavyRotation = try container.decodeIfPresent([TrackInfo].self, forKey: .heavyRotation) ?? []
        self.recommendedSimilar = try container.decodeIfPresent([AlbumInfo].self, forKey: .recommendedSimilar) ?? []
        self.genres = try container.decodeIfPresent([ExploreGenre].self, forKey: .genres) ?? []
        self.personalMixes = try container.decodeIfPresent([PlaylistInfo].self, forKey: .personalMixes) ?? []
        self.personalRecommendations = try container.decodeIfPresent([PersonalRecommendationGroup].self, forKey: .personalRecommendations) ?? []
    }
}

// MARK: - Account Health & Server Info

public struct AccountHealthStatus: Codable, Sendable, Equatable {
    public var status: String // "synchronized", "mismatch", "token_expired", "not_authorized"
    public var macAppleId: String?
    public var macDsid: String?
    public var isSubscriptionActive: Bool
    public var macStorefront: String?
    public var macCountryCode: String?
    public var webStorefront: String?
    public var isTokenValid: Bool
    public var isTokenExpired: Bool
    public var isAccountsMatched: Bool
    public var message: String
    public var checkedAt: String?

    public var storefront: String? {
        for candidate in [webStorefront, macStorefront, macCountryCode] {
            if let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case status
        case macAppleId = "mac_apple_id"
        case macDsid = "mac_dsid"
        case isSubscriptionActive = "is_subscription_active"
        case macStorefront = "mac_storefront"
        case macCountryCode = "mac_country_code"
        case webStorefront = "web_storefront"
        case isTokenValid = "is_token_valid"
        case isTokenExpired = "is_token_expired"
        case isAccountsMatched = "is_accounts_matched"
        case message
        case checkedAt = "checked_at"
    }

    public init(
        status: String = "not_authorized",
        macAppleId: String? = nil,
        macDsid: String? = nil,
        isSubscriptionActive: Bool = false,
        macStorefront: String? = nil,
        macCountryCode: String? = nil,
        webStorefront: String? = nil,
        isTokenValid: Bool = false,
        isTokenExpired: Bool = false,
        isAccountsMatched: Bool = false,
        message: String = "",
        checkedAt: String? = nil
    ) {
        self.status = status
        self.macAppleId = macAppleId
        self.macDsid = macDsid
        self.isSubscriptionActive = isSubscriptionActive
        self.macStorefront = macStorefront
        self.macCountryCode = macCountryCode
        self.webStorefront = webStorefront
        self.isTokenValid = isTokenValid
        self.isTokenExpired = isTokenExpired
        self.isAccountsMatched = isAccountsMatched
        self.message = message
        self.checkedAt = checkedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(String.self, forKey: .status) ?? "not_authorized"
        self.macAppleId = try container.decodeIfPresent(String.self, forKey: .macAppleId)
        self.macDsid = try container.decodeIfPresent(String.self, forKey: .macDsid)
        self.isSubscriptionActive = try container.decodeIfPresent(Bool.self, forKey: .isSubscriptionActive) ?? false
        self.macStorefront = try container.decodeIfPresent(String.self, forKey: .macStorefront)
        self.macCountryCode = try container.decodeIfPresent(String.self, forKey: .macCountryCode)
        self.webStorefront = try container.decodeIfPresent(String.self, forKey: .webStorefront)
        self.isTokenValid = try container.decodeIfPresent(Bool.self, forKey: .isTokenValid) ?? false
        self.isTokenExpired = try container.decodeIfPresent(Bool.self, forKey: .isTokenExpired) ?? false
        self.isAccountsMatched = try container.decodeIfPresent(Bool.self, forKey: .isAccountsMatched) ?? false
        self.message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
        self.checkedAt = container.decodeFlexibleStringIfPresent(forKey: .checkedAt)
    }
}

public struct UserTokenStatus: Codable, Sendable, Equatable {
    public var hasUserToken: Bool
    public var storefront: String
    public var locale: String

    enum CodingKeys: String, CodingKey {
        case hasUserToken = "has_user_token"
        case storefront
        case locale
    }

    public init(hasUserToken: Bool = false, storefront: String = "us", locale: String = "en-US") {
        self.hasUserToken = hasUserToken
        self.storefront = storefront
        self.locale = locale
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.hasUserToken = try container.decodeIfPresent(Bool.self, forKey: .hasUserToken) ?? false
        self.storefront = try container.decodeIfPresent(String.self, forKey: .storefront) ?? "us"
        self.locale = try container.decodeIfPresent(String.self, forKey: .locale) ?? "en-US"
    }
}

public struct ServerInfoResponse: Codable, Sendable, Equatable {
    public var port: Int
    public var primaryUrl: String
    public var ips: [String]
    public var version: String
    public var gitCommit: String
    public var gitCommitDate: String
    public var aiCuratorEnabled: Bool
    public var isAppleSilicon: Bool
    public var platform: String

    enum CodingKeys: String, CodingKey {
        case port
        case primaryUrl = "primary_url"
        case ips
        case version
        case gitCommit = "git_commit"
        case gitCommitDate = "git_commit_date"
        case aiCuratorEnabled = "ai_curator_enabled"
        case isAppleSilicon = "is_apple_silicon"
        case platform
    }

    public init(
        port: Int = 8080,
        primaryUrl: String = "",
        ips: [String] = [],
        version: String = "3.0.0",
        gitCommit: String = "",
        gitCommitDate: String = "",
        aiCuratorEnabled: Bool = true,
        isAppleSilicon: Bool = true,
        platform: String = "macOS"
    ) {
        self.port = port
        self.primaryUrl = primaryUrl
        self.ips = ips
        self.version = version
        self.gitCommit = gitCommit
        self.gitCommitDate = gitCommitDate
        self.aiCuratorEnabled = aiCuratorEnabled
        self.isAppleSilicon = isAppleSilicon
        self.platform = platform
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.port = try container.decodeIfPresent(Int.self, forKey: .port) ?? 8080
        self.primaryUrl = try container.decodeIfPresent(String.self, forKey: .primaryUrl) ?? ""
        self.ips = try container.decodeIfPresent([String].self, forKey: .ips) ?? []
        self.version = try container.decodeIfPresent(String.self, forKey: .version) ?? "3.0.0"
        self.gitCommit = try container.decodeIfPresent(String.self, forKey: .gitCommit) ?? ""
        self.gitCommitDate = try container.decodeIfPresent(String.self, forKey: .gitCommitDate) ?? ""
        self.aiCuratorEnabled = try container.decodeIfPresent(Bool.self, forKey: .aiCuratorEnabled) ?? false
        self.isAppleSilicon = try container.decodeIfPresent(Bool.self, forKey: .isAppleSilicon) ?? false
        self.platform = try container.decodeIfPresent(String.self, forKey: .platform) ?? "macOS"
    }
}
