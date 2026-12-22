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

/// Unified Artist Detail response returned by `get_artist_detail` (both Library & Apple Music Catalog)
/// and legacy `get_library_artist_detail`.
public typealias ArtistDetailResponse = ArtistLibraryDetailResponse

public struct ArtistLibraryDetailResponse: Codable, Sendable, Equatable {
    public var artist: String
    public var id: String?
    public var genre: String?
    public var artwork: String?
    public var url: String?
    public var inLibrary: Bool
    public var isLibraryView: Bool
    public var trackCount: Int
    public var albumCount: Int
    public var libraryTrackCount: Int
    public var libraryAlbumCount: Int
    public var catalogTrackCount: Int
    public var catalogAlbumCount: Int
    public var albums: [AlbumInfo]
    public var songs: [TrackInfo]

    enum CodingKeys: String, CodingKey {
        case artist
        case name
        case id
        case genre
        case artwork
        case artworkUrl = "artwork_url"
        case url
        case inLibrary = "in_library"
        case isLibraryView = "is_library_view"
        case trackCount = "track_count"
        case albumCount = "album_count"
        case libraryTrackCount = "library_track_count"
        case libraryAlbumCount = "library_album_count"
        case catalogTrackCount = "catalog_track_count"
        case catalogAlbumCount = "catalog_album_count"
        case albums
        case songs
    }

    public init(
        artist: String = "",
        id: String? = nil,
        genre: String? = nil,
        artwork: String? = nil,
        url: String? = nil,
        inLibrary: Bool = true,
        isLibraryView: Bool = true,
        trackCount: Int = 0,
        albumCount: Int = 0,
        libraryTrackCount: Int = 0,
        libraryAlbumCount: Int = 0,
        catalogTrackCount: Int = 0,
        catalogAlbumCount: Int = 0,
        albums: [AlbumInfo] = [],
        songs: [TrackInfo] = []
    ) {
        self.artist = artist
        self.id = id
        self.genre = genre
        self.artwork = artwork
        self.url = url
        self.inLibrary = inLibrary
        self.isLibraryView = isLibraryView
        self.trackCount = trackCount
        self.albumCount = albumCount
        self.libraryTrackCount = libraryTrackCount
        self.libraryAlbumCount = libraryAlbumCount
        self.catalogTrackCount = catalogTrackCount
        self.catalogAlbumCount = catalogAlbumCount
        self.albums = albums
        self.songs = songs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.artist = (try? container.decodeIfPresent(String.self, forKey: .artist))
            ?? (try? container.decodeIfPresent(String.self, forKey: .name))
            ?? ""
        self.id = container.decodeFlexibleStringIfPresent(forKey: .id)
        self.genre = try container.decodeIfPresent(String.self, forKey: .genre)
        self.artwork = (try? container.decodeIfPresent(String.self, forKey: .artwork))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artworkUrl))
        self.url = try container.decodeIfPresent(String.self, forKey: .url)
        let decodedAlbums = try container.decodeIfPresent([AlbumInfo].self, forKey: .albums) ?? []
        let decodedSongs = try container.decodeIfPresent([TrackInfo].self, forKey: .songs) ?? []
        self.albums = decodedAlbums
        self.songs = decodedSongs
        self.albumCount = container.decodeFlexibleIntIfPresent(forKey: .albumCount) ?? decodedAlbums.count
        self.trackCount = container.decodeFlexibleIntIfPresent(forKey: .trackCount) ?? decodedSongs.count
        let decodedIsLibView = container.decodeFlexibleBoolIfPresent(forKey: .isLibraryView) ?? true
        self.isLibraryView = decodedIsLibView
        let decodedLibTracks = container.decodeFlexibleIntIfPresent(forKey: .libraryTrackCount) ?? (decodedIsLibView ? self.trackCount : 0)
        let decodedLibAlbums = container.decodeFlexibleIntIfPresent(forKey: .libraryAlbumCount) ?? (decodedIsLibView ? self.albumCount : 0)
        self.libraryTrackCount = decodedLibTracks
        self.libraryAlbumCount = decodedLibAlbums
        self.catalogTrackCount = container.decodeFlexibleIntIfPresent(forKey: .catalogTrackCount) ?? (!decodedIsLibView ? self.trackCount : 0)
        self.catalogAlbumCount = container.decodeFlexibleIntIfPresent(forKey: .catalogAlbumCount) ?? (!decodedIsLibView ? self.albumCount : 0)
        self.inLibrary = container.decodeFlexibleBoolIfPresent(forKey: .inLibrary) ?? (decodedIsLibView || decodedLibTracks > 0)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(artist, forKey: .artist)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encodeIfPresent(genre, forKey: .genre)
        try container.encodeIfPresent(artwork, forKey: .artwork)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encode(inLibrary, forKey: .inLibrary)
        try container.encode(isLibraryView, forKey: .isLibraryView)
        try container.encode(trackCount, forKey: .trackCount)
        try container.encode(albumCount, forKey: .albumCount)
        try container.encode(libraryTrackCount, forKey: .libraryTrackCount)
        try container.encode(libraryAlbumCount, forKey: .libraryAlbumCount)
        try container.encode(catalogTrackCount, forKey: .catalogTrackCount)
        try container.encode(catalogAlbumCount, forKey: .catalogAlbumCount)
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
    public var updateAvailable: Bool
    public var latestVersion: String?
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
        case updateAvailable = "update_available"
        case latestVersion = "latest_version"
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
        version: String = "3.1.0",
        updateAvailable: Bool = false,
        latestVersion: String? = nil,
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
        self.updateAvailable = updateAvailable
        self.latestVersion = latestVersion
        self.gitCommit = gitCommit
        self.gitCommitDate = gitCommitDate
        self.aiCuratorEnabled = aiCuratorEnabled
        self.isAppleSilicon = isAppleSilicon
        self.platform = platform
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.port = container.decodeFlexibleIntIfPresent(forKey: .port) ?? 8080
        self.primaryUrl = (try? container.decodeIfPresent(String.self, forKey: .primaryUrl)) ?? ""
        self.ips = (try? container.decodeIfPresent([String].self, forKey: .ips)) ?? []
        let decodedVer = (try? container.decodeIfPresent(String.self, forKey: .version)) ?? "3.1.0"
        self.version = decodedVer
        self.updateAvailable = container.decodeFlexibleBoolIfPresent(forKey: .updateAvailable) ?? false
        self.latestVersion = container.decodeFlexibleStringIfPresent(forKey: .latestVersion)
        self.gitCommit = (try? container.decodeIfPresent(String.self, forKey: .gitCommit)) ?? ""
        self.gitCommitDate = (try? container.decodeIfPresent(String.self, forKey: .gitCommitDate)) ?? ""
        self.aiCuratorEnabled = container.decodeFlexibleBoolIfPresent(forKey: .aiCuratorEnabled) ?? false
        self.isAppleSilicon = container.decodeFlexibleBoolIfPresent(forKey: .isAppleSilicon) ?? false
        self.platform = (try? container.decodeIfPresent(String.self, forKey: .platform)) ?? "macOS"
    }
}

// MARK: - Remote Server Software Update (GitHub Releases Headless OTA)

public enum ServerSoftwareUpdatePhase: String, Codable, Sendable, Equatable {
    case idle = "idle"
    case checking = "checking"
    case upToDate = "up_to_date"
    case updateAvailable = "update_available"
    case downloading = "downloading"
    case verifying = "verifying"
    case installing = "installing"
    case restarting = "restarting"
    case error = "error"

    public init(rawWireValue: String?) {
        let normalized = (rawWireValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self = Self(rawValue: normalized) ?? .idle
    }

    public var isInstallingOrRestarting: Bool {
        switch self {
        case .downloading, .verifying, .installing, .restarting:
            return true
        default:
            return false
        }
    }

    public var isBusyPhase: Bool {
        self == .checking || isInstallingOrRestarting
    }
}

public struct ServerSoftwareReleaseInfo: Codable, Sendable, Equatable {
    public var version: String
    public var tagName: String
    public var title: String
    public var notesSummary: String
    public var htmlURL: String
    public var dmgDownloadURL: String
    public var sha256DownloadURL: String?
    public var dmgSizeBytes: Int64
    public var publishedAt: String

    enum CodingKeys: String, CodingKey {
        case version
        case tagName = "tag_name"
        case title
        case notesSummary = "notes_summary"
        case htmlURL = "html_url"
        case dmgDownloadURL = "dmg_download_url"
        case sha256DownloadURL = "sha256_download_url"
        case dmgSizeBytes = "dmg_size_bytes"
        case publishedAt = "published_at"
    }

    public init(
        version: String = "",
        tagName: String = "",
        title: String = "",
        notesSummary: String = "",
        htmlURL: String = "",
        dmgDownloadURL: String = "",
        sha256DownloadURL: String? = nil,
        dmgSizeBytes: Int64 = 0,
        publishedAt: String = ""
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.notesSummary = notesSummary
        self.htmlURL = htmlURL
        self.dmgDownloadURL = dmgDownloadURL
        self.sha256DownloadURL = sha256DownloadURL
        self.dmgSizeBytes = dmgSizeBytes
        self.publishedAt = publishedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.version = container.decodeFlexibleStringIfPresent(forKey: .version) ?? ""
        self.tagName = container.decodeFlexibleStringIfPresent(forKey: .tagName) ?? ""
        self.title = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? ""
        self.notesSummary = (try? container.decodeIfPresent(String.self, forKey: .notesSummary)) ?? ""
        self.htmlURL = (try? container.decodeIfPresent(String.self, forKey: .htmlURL)) ?? ""
        self.dmgDownloadURL = (try? container.decodeIfPresent(String.self, forKey: .dmgDownloadURL)) ?? ""
        self.sha256DownloadURL = try? container.decodeIfPresent(String.self, forKey: .sha256DownloadURL)
        if let i64 = try? container.decodeIfPresent(Int64.self, forKey: .dmgSizeBytes) {
            self.dmgSizeBytes = i64
        } else if let flex = container.decodeFlexibleIntIfPresent(forKey: .dmgSizeBytes) {
            self.dmgSizeBytes = Int64(flex)
        } else {
            self.dmgSizeBytes = 0
        }
        self.publishedAt = container.decodeFlexibleStringIfPresent(forKey: .publishedAt) ?? ""
    }
}

public struct ServerSoftwareUpdateStatus: Codable, Sendable, Equatable {
    public var currentVersion: String
    public var latestVersion: String
    public var phase: ServerSoftwareUpdatePhase
    public var updateAvailable: Bool
    public var isBusy: Bool
    public var progress: Double
    public var downloadedBytes: Int64
    public var totalBytes: Int64
    public var canInstallRemotely: Bool
    public var cannotInstallReason: String?
    public var lastCheckedAt: Double?
    public var error: String?
    public var release: ServerSoftwareReleaseInfo?

    enum CodingKeys: String, CodingKey {
        case currentVersion = "current_version"
        case latestVersion = "latest_version"
        case phase
        case updateAvailable = "update_available"
        case isBusy = "is_busy"
        case progress
        case downloadedBytes = "downloaded_bytes"
        case totalBytes = "total_bytes"
        case canInstallRemotely = "can_install_remotely"
        case cannotInstallReason = "cannot_install_reason"
        case lastCheckedAt = "last_checked_at"
        case error
        case release
    }

    public init(
        currentVersion: String = "3.1.0",
        latestVersion: String? = nil,
        phase: ServerSoftwareUpdatePhase = .idle,
        updateAvailable: Bool = false,
        isBusy: Bool = false,
        progress: Double = 0.0,
        downloadedBytes: Int64 = 0,
        totalBytes: Int64 = 0,
        canInstallRemotely: Bool = true,
        cannotInstallReason: String? = nil,
        lastCheckedAt: Double? = nil,
        error: String? = nil,
        release: ServerSoftwareReleaseInfo? = nil
    ) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion ?? currentVersion
        self.phase = phase
        self.updateAvailable = updateAvailable
        self.isBusy = isBusy
        self.progress = min(1.0, max(0.0, progress))
        self.downloadedBytes = downloadedBytes
        self.totalBytes = totalBytes
        self.canInstallRemotely = canInstallRemotely
        self.cannotInstallReason = cannotInstallReason
        self.lastCheckedAt = lastCheckedAt
        self.error = error
        self.release = release
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let curVer = container.decodeFlexibleStringIfPresent(forKey: .currentVersion) ?? "3.1.0"
        self.currentVersion = curVer.isEmpty ? "3.1.0" : curVer
        let latVer = container.decodeFlexibleStringIfPresent(forKey: .latestVersion) ?? self.currentVersion
        self.latestVersion = latVer.isEmpty ? self.currentVersion : latVer
        let rawPhase = try? container.decodeIfPresent(String.self, forKey: .phase)
        self.phase = ServerSoftwareUpdatePhase(rawWireValue: rawPhase)
        self.updateAvailable = container.decodeFlexibleBoolIfPresent(forKey: .updateAvailable) ?? false
        self.isBusy = container.decodeFlexibleBoolIfPresent(forKey: .isBusy) ?? false
        let rawProg = container.decodeFlexibleDoubleIfPresent(forKey: .progress) ?? 0.0
        self.progress = rawProg.isFinite ? min(1.0, max(0.0, rawProg)) : 0.0
        if let dl64 = try? container.decodeIfPresent(Int64.self, forKey: .downloadedBytes) {
            self.downloadedBytes = dl64
        } else if let dlFlex = container.decodeFlexibleIntIfPresent(forKey: .downloadedBytes) {
            self.downloadedBytes = Int64(dlFlex)
        } else {
            self.downloadedBytes = 0
        }
        if let tot64 = try? container.decodeIfPresent(Int64.self, forKey: .totalBytes) {
            self.totalBytes = tot64
        } else if let totFlex = container.decodeFlexibleIntIfPresent(forKey: .totalBytes) {
            self.totalBytes = Int64(totFlex)
        } else {
            self.totalBytes = 0
        }
        self.canInstallRemotely = container.decodeFlexibleBoolIfPresent(forKey: .canInstallRemotely) ?? true
        let rawReason = (try? container.decodeIfPresent(String.self, forKey: .cannotInstallReason))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.cannotInstallReason = (rawReason?.isEmpty == false) ? rawReason : nil
        self.lastCheckedAt = container.decodeFlexibleDoubleIfPresent(forKey: .lastCheckedAt)
        let rawErr = (try? container.decodeIfPresent(String.self, forKey: .error))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.error = (rawErr?.isEmpty == false) ? rawErr : nil
        self.release = try? container.decodeIfPresent(ServerSoftwareReleaseInfo.self, forKey: .release)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(currentVersion, forKey: .currentVersion)
        try container.encode(latestVersion, forKey: .latestVersion)
        try container.encode(phase.rawValue, forKey: .phase)
        try container.encode(updateAvailable, forKey: .updateAvailable)
        try container.encode(isBusy, forKey: .isBusy)
        try container.encode(progress, forKey: .progress)
        try container.encode(downloadedBytes, forKey: .downloadedBytes)
        try container.encode(totalBytes, forKey: .totalBytes)
        try container.encode(canInstallRemotely, forKey: .canInstallRemotely)
        try container.encodeIfPresent(cannotInstallReason, forKey: .cannotInstallReason)
        try container.encodeIfPresent(lastCheckedAt, forKey: .lastCheckedAt)
        try container.encodeIfPresent(error, forKey: .error)
        try container.encodeIfPresent(release, forKey: .release)
    }

    public var effectiveIsBusy: Bool {
        isBusy || phase.isBusyPhase
    }

    public var progressPercent: Int {
        min(100, max(0, Int((progress * 100.0).rounded())))
    }

    public var localizedCannotInstallReason: String? {
        Self.localizeKnownServerMessage(cannotInstallReason)
    }

    public var localizedErrorMessage: String? {
        Self.localizeKnownServerMessage(error)
    }

    private static func localizeKnownServerMessage(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        let lower = trimmed.lowercased()
        if lower.contains("outside an .app bundle") || lower.contains("вне пакета .app") {
            return AMRLocalization.string(
                "sw_update.reason.dev_bundle",
                en: "Running outside an .app bundle (development build)",
                ru: "Запущено вне пакета .app (режим разработки)"
            )
        }
        if lower.contains("move audio & music remote.app") || lower.contains("переместите audio & music remote.app") {
            return AMRLocalization.string(
                "sw_update.reason.move_to_applications",
                en: "Move Audio & Music Remote.app to /Applications before updating",
                ru: "Переместите Audio & Music Remote.app в папку /Applications перед обновлением"
            )
        }
        if lower.contains("volume is read-only") || lower.contains("только для чтения") {
            return AMRLocalization.string(
                "sw_update.reason.readonly_volume",
                en: "Application volume is read-only — move the app to /Applications",
                ru: "Том приложения доступен только для чтения — переместите приложение в /Applications"
            )
        }
        if lower.contains("administrator privileges") || lower.contains("прав администратора") {
            return AMRLocalization.string(
                "sw_update.reason.admin_privileges",
                en: "Application folder requires macOS administrator privileges to overwrite",
                ru: "Папка приложения требует прав администратора macOS для перезаписи"
            )
        }
        if lower.contains("disabled for this device") || lower.contains("отключено для этого устройства") {
            return AMRLocalization.string(
                "sw_update.reason.device_disabled",
                en: "Remote software update is disabled for this device in Mac settings",
                ru: "Удалённое обновление ПО сервера отключено для этого устройства в настройках Mac"
            )
        }
        if lower.contains("already in progress") || lower.contains("уже выполняется") {
            return AMRLocalization.string(
                "sw_update.reason.in_progress",
                en: "An update operation is already in progress",
                ru: "Операция обновления уже выполняется"
            )
        }
        if lower.contains("automatic installation is unavailable") || lower.contains("автоматическая установка недоступна") {
            return AMRLocalization.string(
                "sw_update.reason.unavailable",
                en: "Automatic installation is unavailable",
                ru: "Автоматическая установка недоступна"
            )
        }
        return trimmed
    }
}
