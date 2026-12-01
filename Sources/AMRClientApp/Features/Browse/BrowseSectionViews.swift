import AMRKit
import SwiftUI

/// Pure `#000000` OLED Home Feed content reused across iPhone Portrait Tab, iPad Portrait Tab,
/// and iPad Landscape right workspace pane.
public struct HomeFeedContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var session: AMRSessionStore
    public var showEmbeddedPlayerCard: Bool
    public var showBrandHeaderLogo: Bool

    private var isWide: Bool { horizontalSizeClass == .regular }
    public var onOpenNowPlaying: () -> Void
    public var onLaunchSonicBridge: (String) -> Void

    @State private var selectedAlbum: AlbumInfo?
    @State private var selectedPlaylist: PlaylistInfo?
    @State private var actionTrack: TrackInfo?
    @State private var aiWaveResult: AICurateResult?
    @State private var showSystemInfoSheet = false

    public init(
        session: AMRSessionStore,
        showEmbeddedPlayerCard: Bool = true,
        showBrandHeaderLogo: Bool = true,
        onOpenNowPlaying: @escaping () -> Void,
        onLaunchSonicBridge: @escaping (String) -> Void
    ) {
        self.session = session
        self.showEmbeddedPlayerCard = showEmbeddedPlayerCard
        self.showBrandHeaderLogo = showBrandHeaderLogo
        self.onOpenNowPlaying = onOpenNowPlaying
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center, spacing: 12) {
                    Text(AMRLocalization.string("tab.home", en: "Home", ru: "Главная"))
                        .font(.system(size: isWide ? 34 : 36, weight: .bold))
                        .foregroundStyle(OLEDTheme.primaryText)

                    Spacer()

                    if showBrandHeaderLogo {
                        AMRBrandLogoButton(session: session) {
                            showSystemInfoSheet = true
                        }
                    }
                }
                .padding(.top, 4)

                aiAndRadioQuickSection

                if !session.stations.isEmpty {
                    stationsGridSection
                }

                if !session.recentAlbums.isEmpty || !session.albums.isEmpty {
                    albumsCarouselSection
                }

                if !session.playlists.isEmpty {
                    playlistsCarouselSection
                }
            }
            .padding(.horizontal, isWide ? 20 : 16)
            .padding(.top, isWide ? 16 : 10)
            .padding(.bottom, 24)
        }
        .amrTabBarScrollClearance(extra: 8)
        .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.30))
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(session: session, album: album)
        }
        .navigationDestination(item: $selectedPlaylist) { playlist in
            PlaylistDetailView(session: session, playlist: playlist, onNavigateToAlbum: { selectedAlbum = $0 }, onLaunchSonicBridge: onLaunchSonicBridge)
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { selectedAlbum = $0 },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .sheet(item: Binding(
            get: { aiWaveResult.map { IdentifiedAIResult(result: $0) } },
            set: { if $0 == nil { aiWaveResult = nil } }
        )) { wrapped in
            AICurateResultSheet(session: session, result: wrapped.result)
        }
        .sheet(isPresented: $showSystemInfoSheet) {
            AMRSystemInfoSheet(session: session)
        }
    }

    private var aiAndRadioQuickSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AMRLocalization.string("home.ai_radio", en: "AI Curator & Radio", ru: "ИИ-подбор и радио"))
                    .font(.system(size: isWide ? 21 : 22, weight: .bold))
                    .foregroundStyle(OLEDTheme.primaryText)
                Spacer()
                Text(verbatim: "NEURAL ENGINE")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.cyanICE)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if let currentTrack = session.playerStatus.track {
                        quickActionChip(
                            icon: "dot.radiowaves.left.and.right",
                            tint: OLEDTheme.emerald,
                            title: AMRLocalization.string("home.chip.track_radio", en: "Track Radio", ru: "Радио по треку")
                        ) {
                            Task { await session.createRadioFromTrack(currentTrack) }
                        }

                        quickActionChip(
                            icon: "sparkles",
                            tint: OLEDTheme.crimsonLive,
                            title: AMRLocalization.string("home.chip.ai_vibe", en: "AI Vibe Mix", ru: "ИИ по вайбу")
                        ) {
                            Task {
                                if let res = try? await session.curateAIFromTrack(currentTrack, autoPlay: true) {
                                    aiWaveResult = res
                                }
                            }
                        }

                        quickActionChip(icon: "point.topleft.down.curvedto.point.bottomright.up", tint: OLEDTheme.cyanICE, title: "Sonic Bridge") {
                            onLaunchSonicBridge("\(currentTrack.artist) — \(currentTrack.name)")
                        }
                    }

                    ForEach(session.aiCuratorSettings?.suggestions ?? []) { item in
                        quickActionChip(
                            icon: "wand.and.stars",
                            tint: OLEDTheme.amberWarn,
                            title: item.localizedLabel(languageCode: AMRLocalization.currentLanguageCode)
                        ) {
                            Task {
                                let prompt = item.localizedPrompt(languageCode: AMRLocalization.currentLanguageCode)
                                if let res = try? await session.curateAI(prompt: prompt, autoPlay: true, requestId: Int.random(in: 100...9999)) {
                                    aiWaveResult = res
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var stationsGridSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AMRLocalization.string("home.stations", en: "Radio & Stations", ru: "Радио и станции"))
                .font(.system(size: isWide ? 21 : 22, weight: .bold))
                .foregroundStyle(OLEDTheme.primaryText)

            let columns: [GridItem] = isWide
                ? [GridItem(.adaptive(minimum: 132, maximum: 175), spacing: 14)]
                : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

            LazyVGrid(columns: columns, spacing: isWide ? 14 : 12) {
                ForEach(session.stations.prefix(6)) { station in
                    Button {
                        HapticsManager.transportAction()
                        Task { await session.playStation(station) }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ArtworkImageView(
                                artworkPath: station.artwork,
                                transport: session.currentTransport,
                                cornerRadius: 12,
                                fallbackSymbol: "dot.radiowaves.left.and.right"
                            )
                            .aspectRatio(1, contentMode: .fit)

                            HStack(spacing: 4) {
                                if station.isLive {
                                    Circle().fill(OLEDTheme.crimsonLive).frame(width: 6, height: 6)
                                }
                                Text(station.name)
                                    .font(.system(size: isWide ? 14 : 12, weight: .semibold))
                                    .foregroundStyle(OLEDTheme.primaryText)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var albumsCarouselSection: some View {
        let items = session.recentAlbums.isEmpty ? session.albums : session.recentAlbums
        return VStack(alignment: .leading, spacing: 10) {
            Text(AMRLocalization.string("home.recent_albums", en: "Albums", ru: "Альбомы"))
                .font(.system(size: isWide ? 21 : 22, weight: .bold))
                .foregroundStyle(OLEDTheme.primaryText)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: isWide ? 14 : 12) {
                    ForEach(items.prefix(12)) { album in
                        Button {
                            HapticsManager.tap()
                            selectedAlbum = album
                        } label: {
                            AlbumGridCard(
                                album: album,
                                transport: session.currentTransport,
                                cardWidth: isWide ? 164 : 136,
                                isWideTypography: isWide
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                Task { await session.playAlbum(album) }
                            } label: {
                                Label(AMRLocalization.string("album.play", en: "Play Album", ru: "Слушать альбом"), systemImage: "play.fill")
                            }
                            Button {
                                Task { await session.createRadioFromArtist(album.artist) }
                            } label: {
                                Label(AMRLocalization.string("artist.radio", en: "Artist Radio", ru: "Радио по артисту"), systemImage: "dot.radiowaves.left.and.right")
                            }
                        }
                    }
                }
            }
        }
    }

    private var playlistsCarouselSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AMRLocalization.string("tab.playlists", en: "Playlists", ru: "Плейлисты"))
                .font(.system(size: isWide ? 21 : 22, weight: .bold))
                .foregroundStyle(OLEDTheme.primaryText)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: isWide ? 14 : 12) {
                    ForEach(session.playlists.prefix(10), id: \.stableId) { playlist in
                        Button {
                            HapticsManager.tap()
                            selectedPlaylist = playlist
                        } label: {
                            PlaylistGridCard(
                                playlist: playlist,
                                transport: session.currentTransport,
                                cardWidth: isWide ? 164 : 126,
                                isWideTypography: isWide
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func quickActionChip(icon: String, tint: Color, title: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticsManager.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .singleLineNoWrap(fixedHorizontal: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(OLEDTheme.surfaceCard, in: Capsule())
            .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Playlists Detail & Tab

public struct PlaylistDetailView: View {
    @Bindable var session: AMRSessionStore
    public let playlist: PlaylistInfo
    public var onNavigateToAlbum: ((AlbumInfo) -> Void)?
    public var onLaunchSonicBridge: ((String) -> Void)?

    @State private var tracks: [TrackInfo] = []
    @State private var isLoading = true
    @State private var actionTrack: TrackInfo?

    public init(
        session: AMRSessionStore,
        playlist: PlaylistInfo,
        onNavigateToAlbum: ((AlbumInfo) -> Void)? = nil,
        onLaunchSonicBridge: ((String) -> Void)? = nil
    ) {
        self.session = session
        self.playlist = playlist
        self.onNavigateToAlbum = onNavigateToAlbum
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    public var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        ArtworkImageView(
                            artworkPath: playlist.artworkUrl,
                            transport: session.currentTransport,
                            cornerRadius: 12,
                            fallbackSymbol: "music.note.list"
                        )
                        .frame(width: 76, height: 76)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(playlist.name)
                                .font(.headline)
                                .foregroundStyle(OLEDTheme.primaryText)
                            Text(
                                AMRLocalization.format(
                                    "playlist.track_count",
                                    en: "%d tracks",
                                    ru: "%d треков",
                                    tracks.isEmpty ? playlist.trackCount : tracks.count
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(OLEDTheme.secondaryText)
                            .singleLineNoWrap()
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            HapticsManager.transportAction()
                            Task {
                                await session.playPlaylist(
                                    playlist,
                                    tracks: tracks.isEmpty ? nil : tracks,
                                    trackIndex: tracks.isEmpty ? nil : 1,
                                    shuffle: false
                                )
                            }
                        } label: {
                            Label(AMRLocalization.string("common.play", en: "Play", ru: "Слушать"), systemImage: "play.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.white)
                                .singleLineNoWrap(fixedHorizontal: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(OLEDTheme.crimsonLive)

                        Button {
                            HapticsManager.transportAction()
                            Task {
                                await session.playPlaylist(
                                    playlist,
                                    tracks: tracks.isEmpty ? nil : tracks,
                                    shuffle: true
                                )
                            }
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.subheadline.weight(.bold))
                        }
                        .buttonStyle(.bordered)
                        .tint(OLEDTheme.primaryText)

                        Spacer(minLength: 0)
                    }
                }
                .listRowBackground(Color.clear)
            }

            if isLoading && tracks.isEmpty {
                ProgressView()
                    .tint(OLEDTheme.primaryText)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            } else if tracks.isEmpty {
                Text(AMRLocalization.string("playlist.empty", en: "Playlist has no tracks.", ru: "В плейлисте нет треков."))
                    .font(.subheadline)
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
                    TrackRowView(
                        session: session,
                        track: track,
                        onPlay: {
                            Task {
                                await session.playPlaylist(
                                    playlist,
                                    tracks: tracks,
                                    trackIndex: idx + 1,
                                    trackId: track.catalogId ?? track.id
                                )
                            }
                        }
                    ) {
                        actionTrack = track
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .amrTabBarScrollClearance(extra: 16)
        .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: playlist.stableId) {
            if let cached = session.cachedPlaylistTracks(for: playlist), !cached.isEmpty {
                tracks = cached
                isLoading = false
            } else {
                isLoading = true
            }
            if let fetched = try? await session.fetchPlaylistTracks(playlist), !fetched.isEmpty {
                tracks = fetched
            } else if let cached = session.cachedPlaylistTracks(for: playlist), !cached.isEmpty {
                tracks = cached
            }
            isLoading = false
        }
        .onChange(of: session.playlistTracksByKey) { _, _ in
            if let updated = session.cachedPlaylistTracks(for: playlist), !updated.isEmpty {
                tracks = updated
                isLoading = false
            }
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: onNavigateToAlbum,
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
    }
}

public struct PlaylistsContentView: View {
    @Bindable var session: AMRSessionStore
    public var isDesktopSplit: Bool
    public var onLaunchSonicBridge: (String) -> Void

    @State private var selectedAlbum: AlbumInfo?
    @State private var selectedPlaylist: PlaylistInfo?
    @State private var isRefreshing = false

    public init(
        session: AMRSessionStore,
        isDesktopSplit: Bool = false,
        onLaunchSonicBridge: @escaping (String) -> Void
    ) {
        self.session = session
        self.isDesktopSplit = isDesktopSplit
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    public var body: some View {
        Group {
            if isDesktopSplit {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        PWASectionHeader(
                            title: AMRLocalization.string("tab.playlists", en: "Playlists", ru: "Плейлисты"),
                            subtitle: AMRLocalization.format("playlists.total", en: "%d playlists", ru: "Плейлистов: %d", session.playlists.count)
                        ) {
                            refreshButton
                        }

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 160, maximum: 205), spacing: 16)],
                            spacing: 20
                        ) {
                            ForEach(session.playlists, id: \.stableId) { playlist in
                                Button {
                                    HapticsManager.tap()
                                    selectedPlaylist = playlist
                                } label: {
                                    PlaylistGridCard(
                                        playlist: playlist,
                                        transport: session.currentTransport,
                                        cardWidth: nil,
                                        isWideTypography: true,
                                        onQuickPlay: {
                                            HapticsManager.transportAction()
                                            Task { await session.playPlaylist(playlist) }
                                        }
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .padding(.bottom, 28)
                }
                .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
                .toolbar(.hidden, for: .navigationBar)
            } else {
                List(session.playlists, id: \.stableId) { playlist in
                    NavigationLink {
                        PlaylistDetailView(
                            session: session,
                            playlist: playlist,
                            onNavigateToAlbum: { selectedAlbum = $0 },
                            onLaunchSonicBridge: onLaunchSonicBridge
                        )
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkImageView(
                                artworkPath: playlist.artworkUrl,
                                transport: session.currentTransport,
                                cornerRadius: 10,
                                fallbackSymbol: "music.note.list"
                            )
                            .frame(width: 52, height: 52)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(playlist.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(OLEDTheme.primaryText)
                                Text(
                                    AMRLocalization.format(
                                        "playlist.track_count",
                                        en: "%d tracks",
                                        ru: "%d треков",
                                        playlist.trackCount
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(OLEDTheme.secondaryText)
                            }

                            Spacer()

                            Button {
                                HapticsManager.transportAction()
                                Task { await session.playPlaylist(playlist) }
                            } label: {
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(OLEDTheme.primaryText)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(OLEDTheme.hairlineBorder)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .amrTabBarScrollClearance(extra: 16)
                .refreshable {
                    await session.refreshPlaylists(force: true)
                }
                .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
                .navigationTitle(AMRLocalization.string("tab.playlists", en: "Playlists", ru: "Плейлисты"))
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        refreshButton
                    }
                }
            }
        }
        .navigationDestination(item: $selectedPlaylist) { playlist in
            PlaylistDetailView(
                session: session,
                playlist: playlist,
                onNavigateToAlbum: { selectedAlbum = $0 },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(session: session, album: album, onLaunchSonicBridge: onLaunchSonicBridge)
        }
    }

    private var refreshButton: some View {
        Button {
            guard !isRefreshing else { return }
            HapticsManager.tap()
            Task {
                isRefreshing = true
                await session.refreshPlaylists(force: true)
                isRefreshing = false
            }
        } label: {
            Group {
                if isRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .foregroundStyle(OLEDTheme.primaryText)
            .padding(isDesktopSplit ? 8 : 0)
            .background(isDesktopSplit ? Color.white.opacity(0.08) : Color.clear, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Library Content

public struct LibraryContentView: View {
    @Bindable var session: AMRSessionStore
    public var isDesktopSplit: Bool
    public var onLaunchSonicBridge: (String) -> Void

    @State private var segment: LibrarySegment
    @State private var filterText: String = ""
    @State private var isRefreshing = false
    @State private var actionTrack: TrackInfo?
    @State private var selectedAlbum: AlbumInfo?
    @State private var selectedArtist: ArtistInfo?

    private enum LibrarySegment: String, CaseIterable {
        case recent
        case artists
        case albums
        case songs

        var title: String {
            switch self {
            case .recent: return AMRLocalization.string("lib.recent", en: "Recent", ru: "Недавние")
            case .artists: return AMRLocalization.string("lib.artists", en: "Artists", ru: "Артисты")
            case .albums: return AMRLocalization.string("lib.albums", en: "Albums", ru: "Альбомы")
            case .songs: return AMRLocalization.string("lib.songs", en: "Songs", ru: "Треки")
            }
        }
    }

    public init(
        session: AMRSessionStore,
        isDesktopSplit: Bool = false,
        onLaunchSonicBridge: @escaping (String) -> Void
    ) {
        self.session = session
        self.isDesktopSplit = isDesktopSplit
        self.onLaunchSonicBridge = onLaunchSonicBridge
        _segment = State(initialValue: .recent)
    }

    private var filteredArtists: [ArtistInfo] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return session.artists }
        return session.artists.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    private var filteredAlbums: [AlbumInfo] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return session.albums }
        return session.albums.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q)
        }
    }

    private var filteredSongs: [TrackInfo] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return session.songs }
        return session.songs.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || $0.artist.localizedCaseInsensitiveContains(q)
                || $0.album.localizedCaseInsensitiveContains(q)
        }
    }

    private var resolvedRecentAlbums: [AlbumInfo] {
        session.recentAlbums.isEmpty ? session.albums : session.recentAlbums
    }

    private var resolvedRecentTracks: [TrackInfo] {
        session.recentTracks.isEmpty ? session.songs : session.recentTracks
    }

    public var body: some View {
        Group {
            if isDesktopSplit {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        PWASectionHeader(
                            title: AMRLocalization.string("tab.library", en: "Library", ru: "Медиатека")
                        ) {
                            HStack(spacing: 8) {
                                subtabBar
                                refreshButton
                            }
                        }

                        if segment != .recent {
                            libraryControlsBar
                                .padding(.horizontal, 20)
                        }

                        desktopLibraryBody
                            .padding(.horizontal, 20)
                    }
                    .padding(.bottom, 28)
                }
                .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
                .toolbar(.hidden, for: .navigationBar)
            } else {
                VStack(spacing: 0) {
                    subtabBar
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)

                    if segment != .recent {
                        libraryControlsBar
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }

                    mobileLibraryList
                }
                .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
                .navigationTitle(AMRLocalization.string("tab.library", en: "Library", ru: "Медиатека"))
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        refreshButton
                    }
                }
            }
        }
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(
                session: session,
                album: album,
                isLibrarySource: true,
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .navigationDestination(item: $selectedArtist) { artist in
            ArtistDetailView(
                session: session,
                artist: artist,
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { selectedAlbum = $0 },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        #if DEBUG
        .task(id: session.albums.count) {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--lib-artists") {
                segment = .artists
            } else if args.contains("--lib-albums") {
                segment = .albums
            } else if args.contains("--lib-songs") {
                segment = .songs
            } else if args.contains("--lib-recent") {
                segment = .recent
            }
            if args.contains("--open-album"), selectedAlbum == nil, let first = session.albums.first {
                try? await Task.sleep(for: .milliseconds(150))
                selectedAlbum = first
            } else if args.contains("--open-artist"), selectedArtist == nil, let first = session.artists.first {
                try? await Task.sleep(for: .milliseconds(150))
                selectedArtist = first
            }
        }
        #endif
    }

    @ViewBuilder
    private var mobileLibraryList: some View {
        List {
            switch segment {
            case .recent:
                if !resolvedRecentAlbums.isEmpty {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(resolvedRecentAlbums) { album in
                                    Button {
                                        HapticsManager.tap()
                                        selectedAlbum = album
                                    } label: {
                                        AlbumGridCard(
                                            album: album,
                                            transport: session.currentTransport,
                                            cardWidth: 132,
                                            isWideTypography: false
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        Text(AMRLocalization.string("lib.recent_albums", en: "Recent Albums", ru: "Недавние альбомы"))
                            .foregroundStyle(OLEDTheme.secondaryText)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                if !resolvedRecentTracks.isEmpty {
                    Section {
                        ForEach(Array(resolvedRecentTracks.enumerated()), id: \.offset) { idx, track in
                            TrackRowView(
                                session: session,
                                track: track,
                                onPlay: {
                                    Task {
                                        await session.playTrackWindow(
                                            tracks: resolvedRecentTracks,
                                            at: idx,
                                            queueName: AMRLocalization.string("lib.recent", en: "Recent", ru: "Недавние")
                                        )
                                    }
                                }
                            ) {
                                actionTrack = track
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(OLEDTheme.hairlineBorder)
                        }
                    } header: {
                        Text(AMRLocalization.string("lib.recent_tracks", en: "Recent Tracks", ru: "Недавние треки"))
                            .foregroundStyle(OLEDTheme.secondaryText)
                    }
                }

            case .albums:
                ForEach(filteredAlbums) { album in
                    Button {
                        HapticsManager.tap()
                        selectedAlbum = album
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkImageView(
                                artworkPath: album.artwork,
                                transport: session.currentTransport,
                                cornerRadius: 8
                            )
                            .frame(width: 48, height: 48)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(OLEDTheme.primaryText)
                                Text(album.artist)
                                    .font(.caption)
                                    .foregroundStyle(OLEDTheme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.bold())
                                .foregroundStyle(OLEDTheme.tertiaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(OLEDTheme.hairlineBorder)
                }

            case .artists:
                ForEach(filteredArtists, id: \.stableId) { artist in
                    Button {
                        HapticsManager.tap()
                        selectedArtist = artist
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(artist.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(OLEDTheme.primaryText)
                                Text(
                                    AMRLocalization.format(
                                        "artist.album_count",
                                        en: "%d albums",
                                        ru: "Альбомов: %d",
                                        artist.albumCount ?? 0
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(OLEDTheme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.bold())
                                .foregroundStyle(OLEDTheme.tertiaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            selectedArtist = artist
                        } label: {
                            Label(AMRLocalization.string("artist.open", en: "Open Artist", ru: "Открыть артиста"), systemImage: "music.mic")
                        }
                        Button {
                            Task { await session.createRadioFromArtist(artist.name) }
                        } label: {
                            Label(AMRLocalization.string("artist.radio", en: "Artist Radio", ru: "Радио по артисту"), systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(OLEDTheme.hairlineBorder)
                }

            case .songs:
                ForEach(Array(filteredSongs.enumerated()), id: \.offset) { idx, track in
                    TrackRowView(
                        session: session,
                        track: track,
                        onPlay: {
                            Task {
                                await session.playTrackWindow(
                                    tracks: filteredSongs,
                                    at: idx,
                                    queueName: AMRLocalization.string("lib.songs", en: "Songs", ru: "Треки")
                                )
                            }
                        }
                    ) {
                        actionTrack = track
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(OLEDTheme.hairlineBorder)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .amrTabBarScrollClearance(extra: 16)
        .refreshable {
            await session.refreshLibrarySections(force: true)
        }
    }

    private var subtabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach([LibrarySegment.recent, .artists, .albums, .songs], id: \.self) { tab in
                    let isSelected = (segment == tab)
                    Button {
                        HapticsManager.tap()
                        withAnimation(.snappy(duration: 0.2)) {
                            segment = tab
                        }
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isSelected ? OLEDTheme.primaryText : OLEDTheme.secondaryText)
                            .singleLineNoWrap(fixedHorizontal: true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                isSelected ? Color.white.opacity(0.14) : Color.white.opacity(0.04),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    isSelected ? Color.white.opacity(0.24) : OLEDTheme.hairlineBorder,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var libraryControlsBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.tertiaryText)
                TextField(
                    AMRLocalization.string("lib.filter.placeholder", en: "Filter", ru: "Фильтр"),
                    text: $filterText
                )
                .font(.subheadline)
                .foregroundStyle(OLEDTheme.primaryText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                if !filterText.isEmpty {
                    Button {
                        filterText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
            )

            if segment == .songs && !filteredSongs.isEmpty {
                Button {
                    HapticsManager.transportAction()
                    Task {
                        await session.playTrackWindow(
                            tracks: filteredSongs,
                            at: 0,
                            shuffle: false,
                            queueName: AMRLocalization.string("lib.songs", en: "Songs", ru: "Треки")
                        )
                    }
                } label: {
                    Image(systemName: "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(9)
                        .background(OLEDTheme.crimsonLive, in: Circle())
                }
                .buttonStyle(.plain)

                Button {
                    HapticsManager.transportAction()
                    Task {
                        await session.playTrackWindow(
                            tracks: filteredSongs,
                            at: 0,
                            shuffle: true,
                            queueName: AMRLocalization.string("lib.songs", en: "Songs", ru: "Треки")
                        )
                    }
                } label: {
                    Image(systemName: "shuffle")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(OLEDTheme.primaryText)
                        .padding(9)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var refreshButton: some View {
        Button {
            guard !isRefreshing else { return }
            HapticsManager.tap()
            Task {
                isRefreshing = true
                await session.refreshLibrarySections(force: true)
                isRefreshing = false
            }
        } label: {
            Group {
                if isRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
            .foregroundStyle(OLEDTheme.primaryText)
            .padding(isDesktopSplit ? 8 : 0)
            .background(isDesktopSplit ? Color.white.opacity(0.08) : Color.clear, in: Circle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var desktopLibraryBody: some View {
        switch segment {
        case .recent:
            VStack(alignment: .leading, spacing: 24) {
                if !resolvedRecentAlbums.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(AMRLocalization.string("lib.recent_albums", en: "Recent Albums", ru: "Недавние альбомы"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(OLEDTheme.primaryText)

                        desktopAlbumGrid(resolvedRecentAlbums)
                    }
                }

                if !resolvedRecentTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(AMRLocalization.string("lib.recent_tracks", en: "Recent Tracks", ru: "Недавние треки"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(OLEDTheme.primaryText)

                        desktopTrackList(
                            resolvedRecentTracks,
                            queueName: AMRLocalization.string("lib.recent", en: "Recent", ru: "Недавние")
                        )
                    }
                }
            }

        case .artists:
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 12)],
                spacing: 12
            ) {
                ForEach(filteredArtists, id: \.stableId) { artist in
                    Button {
                        HapticsManager.tap()
                        selectedArtist = artist
                    } label: {
                        ArtistGridCard(artist: artist, transport: session.currentTransport)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            selectedArtist = artist
                        } label: {
                            Label(AMRLocalization.string("artist.open", en: "Open Artist", ru: "Открыть артиста"), systemImage: "music.mic")
                        }
                        Button {
                            Task { await session.createRadioFromArtist(artist.name) }
                        } label: {
                            Label(AMRLocalization.string("artist.radio", en: "Artist Radio", ru: "Радио по артисту"), systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                }
            }

        case .albums:
            desktopAlbumGrid(filteredAlbums)

        case .songs:
            desktopTrackList(
                filteredSongs,
                queueName: AMRLocalization.string("lib.songs", en: "Songs", ru: "Треки")
            )
        }
    }

    private func desktopAlbumGrid(_ albums: [AlbumInfo]) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 155, maximum: 195), spacing: 16)],
            spacing: 20
        ) {
            ForEach(albums) { album in
                Button {
                    HapticsManager.tap()
                    selectedAlbum = album
                } label: {
                    AlbumGridCard(
                        album: album,
                        transport: session.currentTransport,
                        cardWidth: nil,
                        isWideTypography: true
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        Task { await session.playAlbum(album, source: "library") }
                    } label: {
                        Label(AMRLocalization.string("album.play", en: "Play Album", ru: "Слушать альбом"), systemImage: "play.fill")
                    }
                    Button {
                        Task { await session.createRadioFromArtist(album.artist) }
                    } label: {
                        Label(AMRLocalization.string("artist.radio", en: "Artist Radio", ru: "Радио по артисту"), systemImage: "dot.radiowaves.left.and.right")
                    }
                }
            }
        }
    }

    private func desktopTrackList(_ tracks: [TrackInfo], queueName: String) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
                TrackRowView(
                    session: session,
                    track: track,
                    onPlay: {
                        Task {
                            await session.playTrackWindow(
                                tracks: tracks,
                                at: idx,
                                queueName: queueName
                            )
                        }
                    }
                ) {
                    actionTrack = track
                }
                .padding(.vertical, 6)

                Divider()
                    .overlay(OLEDTheme.hairlineBorder)
            }
        }
    }
}

// MARK: - Queue Content

public struct QueueContentView: View {
    @Bindable var session: AMRSessionStore
    public var isDesktopSplit: Bool
    public var onLaunchSonicBridge: (String) -> Void

    @State private var actionTrack: TrackInfo?
    @State private var selectedAlbum: AlbumInfo?
    @State private var showAllHistory = false
    @State private var showSavePrompt = false
    @State private var savePlaylistName = ""

    public init(
        session: AMRSessionStore,
        isDesktopSplit: Bool = false,
        onLaunchSonicBridge: @escaping (String) -> Void
    ) {
        self.session = session
        self.isDesktopSplit = isDesktopSplit
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    private var resolvedHistoryTracks: [TrackInfo] {
        if !session.queue.historyTracks.isEmpty {
            return session.queue.historyTracks
        }
        let idx = session.queue.currentIndex
        if idx > 0 && idx <= session.queue.tracks.count {
            return Array(session.queue.tracks[..<idx].reversed())
        }
        return []
    }

    private var resolvedCurrentTrack: TrackInfo? {
        if let active = session.playerStatus.track, !active.name.isEmpty {
            return active
        }
        let idx = session.queue.currentIndex
        if session.queue.tracks.indices.contains(idx) {
            return session.queue.tracks[idx]
        }
        return nil
    }

    private var resolvedUpcomingTracks: [TrackInfo] {
        if !session.queue.upcomingTracks.isEmpty {
            return session.queue.upcomingTracks
        }
        let idx = session.queue.currentIndex
        if idx + 1 < session.queue.tracks.count {
            return Array(session.queue.tracks[(idx + 1)...])
        }
        return []
    }

    private var visibleHistoryTracks: [TrackInfo] {
        showAllHistory ? resolvedHistoryTracks : Array(resolvedHistoryTracks.prefix(3))
    }

    private var isQueueEmpty: Bool {
        resolvedHistoryTracks.isEmpty && resolvedCurrentTrack == nil && resolvedUpcomingTracks.isEmpty
    }

    private var allSaveableTracks: [TrackInfo] {
        var result: [TrackInfo] = []
        if let current = resolvedCurrentTrack {
            result.append(current)
        }
        result.append(contentsOf: resolvedUpcomingTracks)
        return result.isEmpty ? session.queue.tracks : result
    }

    public var body: some View {
        Group {
            if isDesktopSplit {
                VStack(spacing: 0) {
                    PWASectionHeader(
                        title: AMRLocalization.string("queue.header", en: "Playback Queue", ru: "Очередь воспроизведения"),
                        subtitle: queueSubtitle
                    ) {
                        HStack(spacing: 8) {
                            if !allSaveableTracks.isEmpty {
                                Button {
                                    HapticsManager.tap()
                                    prepareSaveQueuePrompt()
                                } label: {
                                    Text(AMRLocalization.string("queue.save", en: "Save", ru: "Сохранить"))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(OLEDTheme.primaryText)
                                        .singleLineNoWrap(fixedHorizontal: true)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(Color.white.opacity(0.08), in: Capsule())
                                        .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                            if !resolvedUpcomingTracks.isEmpty {
                                Button {
                                    HapticsManager.tap()
                                    Task { await session.clearQueue() }
                                } label: {
                                    Text(AMRLocalization.string("queue.clear", en: "Clear", ru: "Очистить"))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(OLEDTheme.primaryText)
                                        .singleLineNoWrap(fixedHorizontal: true)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(Color.white.opacity(0.08), in: Capsule())
                                        .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if isQueueEmpty {
                        Spacer()
                        ContentUnavailableView(
                            AMRLocalization.string("queue.empty_title", en: "Queue Is Empty", ru: "Очередь пуста"),
                            systemImage: "music.note.list",
                            description: Text(AMRLocalization.string("queue.empty_desc", en: "Add tracks or albums to start playback.", ru: "Добавьте треки или альбомы для воспроизведения."))
                        )
                        Spacer()
                    } else {
                        queueList
                    }
                }
                .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
                .toolbar(.hidden, for: .navigationBar)
            } else {
                queueList
                    .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
                    .navigationTitle(AMRLocalization.string("tab.queue", en: "Queue", ru: "Очередь"))
                    .navigationBarTitleDisplayMode(.large)
                    .toolbar {
                        if !allSaveableTracks.isEmpty {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button(AMRLocalization.string("queue.save", en: "Save", ru: "Сохранить")) {
                                    prepareSaveQueuePrompt()
                                }
                            }
                        }
                        if !resolvedUpcomingTracks.isEmpty {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button(AMRLocalization.string("queue.clear", en: "Clear", ru: "Очистить")) {
                                    Task { await session.clearQueue() }
                                }
                            }
                        }
                    }
            }
        }
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(session: session, album: album, onLaunchSonicBridge: onLaunchSonicBridge)
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { selectedAlbum = $0 },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .alert(
            AMRLocalization.string("queue.save_title", en: "Save Queue to Playlist", ru: "Сохранить очередь как плейлист"),
            isPresented: $showSavePrompt
        ) {
            TextField(
                AMRLocalization.string("queue.save_placeholder", en: "Playlist name", ru: "Название плейлиста"),
                text: $savePlaylistName
            )
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
            Button(AMRLocalization.string("queue.save_confirm", en: "Save", ru: "Сохранить")) {
                let name = savePlaylistName
                let tracksToSave = allSaveableTracks
                Task { await session.saveQueueToPlaylist(name: name, tracks: tracksToSave) }
            }
        }
    }

    private var queueSubtitle: String {
        let upCount = resolvedUpcomingTracks.count
        if !session.queue.playlist.isEmpty {
            return "\(session.queue.playlist) • \(upCount)"
        }
        return AMRLocalization.format(
            "queue.upcoming_count",
            en: "Up next: %d",
            ru: "Далее: %d",
            upCount
        )
    }

    private func prepareSaveQueuePrompt() {
        if !session.queue.playlist.isEmpty {
            savePlaylistName = session.queue.playlist
        } else {
            savePlaylistName = AMRLocalization.string("queue.default_playlist_name", en: "AMR Queue", ru: "Очередь AMR")
        }
        showSavePrompt = true
    }

    private var queueList: some View {
        List {
            if !resolvedHistoryTracks.isEmpty {
                Section {
                    ForEach(Array(visibleHistoryTracks.enumerated()), id: \.offset) { idx, track in
                        queueTrackRow(
                            track: track,
                            indexLabel: nil,
                            isCurrent: false,
                            dimmed: true
                        ) {
                            HapticsManager.transportAction()
                            Task { await session.playHistoryIndex(idx) }
                        }
                    }

                    if resolvedHistoryTracks.count > 3 {
                        Button {
                            HapticsManager.tap()
                            withAnimation(.snappy(duration: 0.2)) {
                                showAllHistory.toggle()
                            }
                        } label: {
                            Text(
                                showAllHistory
                                    ? AMRLocalization.string("queue.history_collapse", en: "Show Less", ru: "Свернуть историю")
                                    : AMRLocalization.format("queue.history_more", en: "Show All (%d)", ru: "Показать все (%d)", resolvedHistoryTracks.count)
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(OLEDTheme.cyanICE)
                            .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                } header: {
                    Text(AMRLocalization.string("queue.section.history", en: "History", ru: "Ранее"))
                        .foregroundStyle(OLEDTheme.secondaryText)
                }
            }

            if let current = resolvedCurrentTrack {
                Section {
                    queueTrackRow(
                        track: current,
                        indexLabel: nil,
                        isCurrent: true,
                        dimmed: false
                    ) {}
                } header: {
                    Text(AMRLocalization.string("queue.section.now", en: "Now Playing", ru: "Сейчас играет"))
                        .foregroundStyle(OLEDTheme.secondaryText)
                }
            }

            if !resolvedUpcomingTracks.isEmpty {
                Section {
                    ForEach(Array(resolvedUpcomingTracks.enumerated()), id: \.offset) { upcomingIdx, track in
                        queueTrackRow(
                            track: track,
                            indexLabel: String(format: "%02d", upcomingIdx + 1),
                            isCurrent: false,
                            dimmed: false
                        ) {
                            HapticsManager.transportAction()
                            Task { await session.playQueueIndex(upcomingIdx) }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await session.removeQueueIndex(upcomingIdx) }
                            } label: {
                                Label(AMRLocalization.string("common.remove", en: "Remove", ru: "Удалить"), systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    Text(AMRLocalization.string("queue.section.upcoming", en: "Playing Next", ru: "Далее"))
                        .foregroundStyle(OLEDTheme.secondaryText)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .amrTabBarScrollClearance(extra: 16)
    }

    private func queueTrackRow(
        track: TrackInfo,
        indexLabel: String?,
        isCurrent: Bool,
        dimmed: Bool,
        onTap: @escaping () -> Void
    ) -> some View {
        HStack(spacing: isDesktopSplit ? 14 : 12) {
            Button(action: onTap) {
                HStack(spacing: isDesktopSplit ? 14 : 12) {
                    if isDesktopSplit || indexLabel != nil || isCurrent {
                        Group {
                            if isCurrent {
                                Image(systemName: "waveform")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(isDesktopSplit ? OLEDTheme.crimsonLive : OLEDTheme.emerald)
                            } else if let indexLabel {
                                Text(indexLabel)
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(OLEDTheme.tertiaryText)
                            } else {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 12))
                                    .foregroundStyle(OLEDTheme.tertiaryText)
                            }
                        }
                        .frame(width: 24, alignment: .center)
                    }

                    ArtworkImageView(
                        artworkPath: track.artworkUrl,
                        transport: session.currentTransport,
                        cornerRadius: 8
                    )
                    .frame(width: 44, height: 44)
                    .opacity(dimmed ? 0.78 : 1.0)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.name)
                            .font(.system(size: isDesktopSplit ? 14 : 15, weight: isCurrent ? .bold : .medium))
                            .foregroundStyle(isCurrent && isDesktopSplit ? OLEDTheme.crimsonLive : OLEDTheme.primaryText)
                            .lineLimit(1)
                        Text(isDesktopSplit && !track.album.isEmpty ? "\(track.artist) — \(track.album)" : track.artist)
                            .font(.system(size: isDesktopSplit ? 12.5 : 12))
                            .foregroundStyle(isCurrent && !isDesktopSplit ? OLEDTheme.emerald : OLEDTheme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer()

                    if isDesktopSplit, track.duration > 0 {
                        Text(track.formattedDuration)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                HapticsManager.tap()
                actionTrack = track
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
        }
        .listRowInsets(
            isDesktopSplit
                ? EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20)
                : EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)
        )
        .listRowBackground(isCurrent ? Color.white.opacity(0.05) : Color.clear)
        .listRowSeparatorTint(OLEDTheme.hairlineBorder)
    }
}

// MARK: - Shared Helpers

public struct TrackRowView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var session: AMRSessionStore
    public let track: TrackInfo
    public var showLibraryBadge: Bool
    public var onPlay: (() -> Void)?
    public let onActions: () -> Void

    public init(
        session: AMRSessionStore,
        track: TrackInfo,
        showLibraryBadge: Bool = false,
        onPlay: (() -> Void)? = nil,
        onActions: @escaping () -> Void
    ) {
        self.session = session
        self.track = track
        self.showLibraryBadge = showLibraryBadge
        self.onPlay = onPlay
        self.onActions = onActions
    }

    private var isWide: Bool { horizontalSizeClass == .regular }

    public var body: some View {
        let isCurrent = session.playerStatus.track?.name == track.name
            && session.playerStatus.track?.artist == track.artist
        HStack(spacing: isWide ? 14 : 12) {
            Button {
                HapticsManager.transportAction()
                if let onPlay {
                    onPlay()
                } else {
                    Task { await session.playTrack(track) }
                }
            } label: {
                HStack(spacing: isWide ? 14 : 12) {
                    ArtworkImageView(
                        artworkPath: track.artworkUrl,
                        transport: session.currentTransport,
                        cornerRadius: 8
                    )
                    .frame(width: isWide ? 44 : 42, height: isWide ? 44 : 42)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(track.name)
                                .font(.system(size: isWide ? 14 : 15, weight: isCurrent ? .bold : .semibold))
                                .foregroundStyle(OLEDTheme.primaryText)
                                .lineLimit(1)

                            if showLibraryBadge && track.isLocal == true {
                                Text(AMRLocalization.string("search.badge.library", en: "LIB", ru: "МЕДИАТЕКА"))
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(OLEDTheme.emerald)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(OLEDTheme.emerald.opacity(0.14), in: Capsule())
                            }
                        }
                        Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " • "))
                            .font(.system(size: isWide ? 12.5 : 12))
                            .foregroundStyle(isCurrent ? OLEDTheme.emerald : OLEDTheme.secondaryText)
                            .lineLimit(1)
                    }

                    Spacer()

                    if isCurrent {
                        Image(systemName: "waveform")
                            .font(.system(size: 12))
                            .foregroundStyle(OLEDTheme.emerald)
                    } else {
                        Text(track.formattedDuration)
                            .font(.system(size: isWide ? 12.5 : 12).monospacedDigit())
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                HapticsManager.tap()
                onActions()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
        }
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(OLEDTheme.hairlineBorder)
    }
}

private struct IdentifiedAIResult: Identifiable {
    let id = UUID()
    let result: AICurateResult
}

private struct AICurateResultSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: AMRSessionStore
    let result: AICurateResult

    var body: some View {
        NavigationStack {
            List(result.songs) { track in
                TrackRowView(session: session, track: track) {}
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(OLEDTheme.canvasBackground)
            .navigationTitle(result.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AMRLocalization.string("common.done", en: "Done", ru: "Готово")) {
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Shared PWA Desktop/Split Section & Card Helpers

struct PWASectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var horizontalPadding: CGFloat
    var topPadding: CGFloat
    var bottomPadding: CGFloat
    @ViewBuilder let trailing: () -> Trailing

    init(
        title: String,
        subtitle: String? = nil,
        horizontalPadding: CGFloat = 20,
        topPadding: CGFloat = 16,
        bottomPadding: CGFloat = 6,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.horizontalPadding = horizontalPadding
        self.topPadding = topPadding
        self.bottomPadding = bottomPadding
        self.trailing = trailing
    }

    init(
        title: String,
        subtitle: String? = nil,
        horizontalPadding: CGFloat = 20,
        topPadding: CGFloat = 16,
        bottomPadding: CGFloat = 6
    ) where Trailing == EmptyView {
        self.init(
            title: title,
            subtitle: subtitle,
            horizontalPadding: horizontalPadding,
            topPadding: topPadding,
            bottomPadding: bottomPadding,
            trailing: { EmptyView() }
        )
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(1)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            trailing()
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)
    }
}

private struct AlbumGridCard: View {
    let album: AlbumInfo
    let transport: (any AMRTransportProtocol)?
    var cardWidth: CGFloat? = nil
    var isWideTypography: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let cardWidth {
                    ArtworkImageView(
                        artworkPath: album.artwork,
                        transport: transport,
                        cornerRadius: 12,
                        fallbackSymbol: "square.stack"
                    )
                    .frame(width: cardWidth, height: cardWidth)
                } else {
                    ArtworkImageView(
                        artworkPath: album.artwork,
                        transport: transport,
                        cornerRadius: 12,
                        fallbackSymbol: "square.stack"
                    )
                    .aspectRatio(1, contentMode: .fit)
                }
            }

            Text(album.name)
                .font(.system(size: isWideTypography ? 14 : 12, weight: .semibold))
                .foregroundStyle(OLEDTheme.primaryText)
                .lineLimit(1)

            Text(album.artist)
                .font(.system(size: isWideTypography ? 12 : 11))
                .foregroundStyle(OLEDTheme.secondaryText)
                .lineLimit(1)
        }
        .frame(width: cardWidth, alignment: .leading)
    }
}

private struct PlaylistGridCard: View {
    let playlist: PlaylistInfo
    let transport: (any AMRTransportProtocol)?
    var cardWidth: CGFloat? = nil
    var isWideTypography: Bool = true
    var onQuickPlay: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let cardWidth {
                        ArtworkImageView(
                            artworkPath: playlist.artworkUrl,
                            transport: transport,
                            cornerRadius: 14,
                            fallbackSymbol: "music.note.list"
                        )
                        .frame(width: cardWidth, height: cardWidth)
                    } else {
                        ArtworkImageView(
                            artworkPath: playlist.artworkUrl,
                            transport: transport,
                            cornerRadius: 14,
                            fallbackSymbol: "music.note.list"
                        )
                        .aspectRatio(1, contentMode: .fit)
                    }
                }

                if let onQuickPlay {
                    Button {
                        onQuickPlay()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 34, height: 34)
                            .background(.white.opacity(0.92), in: Circle())
                            .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                }
            }

            Text(playlist.name)
                .font(.system(size: isWideTypography ? 14 : 12, weight: .semibold))
                .foregroundStyle(OLEDTheme.primaryText)
                .lineLimit(1)

            Text(
                AMRLocalization.format(
                    "playlist.track_count",
                    en: "%d tracks",
                    ru: "%d треков",
                    playlist.trackCount
                )
            )
            .font(.system(size: isWideTypography ? 12 : 11))
            .foregroundStyle(OLEDTheme.secondaryText)
            .lineLimit(1)
        }
        .frame(width: cardWidth, alignment: .leading)
    }
}

private struct ArtistGridCard: View {
    let artist: ArtistInfo
    var transport: (any AMRTransportProtocol)? = nil

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let art = artist.artwork, !art.isEmpty {
                    ArtworkImageView(
                        artworkPath: art,
                        transport: transport,
                        cornerRadius: 21,
                        fallbackSymbol: "music.mic"
                    )
                } else {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.14), Color.white.opacity(0.04)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                        Text(String(artist.name.prefix(1)).uppercased())
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(OLEDTheme.primaryText)
                    }
                }
            }
            .frame(width: 42, height: 42)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(artist.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(1)
                Text(
                    AMRLocalization.format(
                        "artist.album_count",
                        en: "%d albums",
                        ru: "Альбомов: %d",
                        artist.albumCount ?? 0
                    )
                )
                .font(.system(size: 12))
                .foregroundStyle(OLEDTheme.secondaryText)
                .lineLimit(1)
            }

            Spacer(minLength: 6)

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(OLEDTheme.tertiaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }
}
