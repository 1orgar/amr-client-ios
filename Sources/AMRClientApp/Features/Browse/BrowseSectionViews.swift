import AMRKit
import SwiftUI

// MARK: - PWA Home Screen (`#view-home`)

/// Pure `#000000` OLED Home Feed matching `AMRMac/Web` (`#view-home`, `20-trends-and-animated-plaques.js`,
/// `21-hero-mixes-and-stations.js`, `22-section-tiles-and-navigation.js`) 1:1 in section order,
/// procedural vector Animated Plaques, card proportions, and drilldown behavior.
public struct HomeFeedContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var session: AMRSessionStore
    public var showEmbeddedPlayerCard: Bool
    public var showBrandHeaderLogo: Bool

    private var isWide: Bool { horizontalSizeClass == .regular }
    public var onOpenNowPlaying: () -> Void
    public var onLaunchSonicBridge: (String) -> Void
    public var onSelectGenreQuery: ((String) -> Void)?

    private struct SectionTileItem: Identifiable, Hashable {
        enum Kind: Hashable {
            case album(AlbumInfo)
            case playlist(PlaylistInfo)
            case station(StationInfo)
            case track(TrackInfo)
        }
        let id: String
        let title: String
        let subtitle: String
        let artwork: String
        let isLive: Bool
        let kind: Kind
    }

    private struct SectionGridDestination: Identifiable, Hashable {
        let id = UUID()
        let title: String
        let items: [SectionTileItem]
    }

    @State private var selectedAlbum: AlbumInfo?
    @State private var selectedPlaylist: PlaylistInfo?
    @State private var sectionGridDest: SectionGridDestination?
    @State private var actionTrack: TrackInfo?
    @State private var showSystemInfoSheet = false

    public init(
        session: AMRSessionStore,
        showEmbeddedPlayerCard: Bool = true,
        showBrandHeaderLogo: Bool = true,
        onOpenNowPlaying: @escaping () -> Void,
        onLaunchSonicBridge: @escaping (String) -> Void,
        onSelectGenreQuery: ((String) -> Void)? = nil
    ) {
        self.session = session
        self.showEmbeddedPlayerCard = showEmbeddedPlayerCard
        self.showBrandHeaderLogo = showBrandHeaderLogo
        self.onOpenNowPlaying = onOpenNowPlaying
        self.onLaunchSonicBridge = onLaunchSonicBridge
        self.onSelectGenreQuery = onSelectGenreQuery
        #if DEBUG
        _showSystemInfoSheet = State(
            initialValue: showBrandHeaderLogo && ProcessInfo.processInfo.arguments.contains("--open-system")
        )
        #endif
    }

    // Cold-boot fallback Hero Cards matching PWA `renderHeroCarousel({})`
    private var resolvedHeroCards: [ExploreHeroCard] {
        if let cards = session.exploreFeed?.heroCards, !cards.isEmpty {
            return cards
        }
        return [
            ExploreHeroCard(
                index: 0,
                title: AMRLocalization.string("plaque.personal_title", en: "My Station", ru: "Моя станция"),
                subtitle: "Apple Music",
                tag: AMRLocalization.string("home.tag.station", en: "RADIO STATION", ru: "РАДИОСТАНЦИЯ"),
                id: "station_personal",
                type: "station",
                artwork: "/assets/stations/personal.png"
            ),
            ExploreHeroCard(
                index: 1,
                title: AMRLocalization.string("plaque.discovery_title", en: "Discovery Station", ru: "Станция открытий"),
                subtitle: "Apple Music",
                tag: AMRLocalization.string("home.tag.station", en: "RADIO STATION", ru: "РАДИОСТАНЦИЯ"),
                id: "station_discovery",
                type: "station",
                artwork: "/assets/stations/discovery.png"
            ),
            ExploreHeroCard(
                index: 2,
                title: AMRLocalization.string("plaque.favorites_title", en: "Favorites Mix", ru: "В моём вкусе"),
                subtitle: "Apple Music",
                tag: AMRLocalization.string("home.tag.mix", en: "MIX", ru: "МИКС"),
                id: "favorites_mix",
                type: "playlist",
                artwork: "/assets/stations/favorites.png"
            ),
            ExploreHeroCard(
                index: 3,
                title: AMRLocalization.string("plaque.heavy_title", en: "Heavy Rotation Mix", ru: "Сейчас на повторе"),
                subtitle: "Apple Music",
                tag: AMRLocalization.string("home.tag.mix", en: "MIX", ru: "МИКС"),
                id: "heavy_rotation_mix",
                type: "playlist",
                artwork: "/assets/stations/heavy.png"
            )
        ]
    }

    // Merged & deduplicated New Releases + Top Albums matching PWA `20-trends-and-animated-plaques.js:173-179`
    private var mergedExploreAlbums: [AlbumInfo] {
        let newRel = session.exploreFeed?.newReleases ?? []
        let topAlb = session.exploreFeed?.topAlbums ?? []
        var seen = Set<String>()
        var merged: [AlbumInfo] = []
        for item in (newRel + topAlb) {
            let key = item.id.isEmpty ? "\(item.name.lowercased())|\(item.artist.lowercased())" : item.id
            if seen.insert(key).inserted {
                merged.append(item)
            }
        }
        return merged
    }

    private var mergedStations: [StationInfo] {
        let feedStations = session.exploreFeed?.stations ?? []
        if !feedStations.isEmpty { return feedStations }
        if !session.stations.isEmpty { return session.stations }
        return [
            StationInfo(
                id: "station_am1",
                name: "Apple Music 1",
                subtitle: AMRLocalization.string("st.am1_sub", en: "Live Global Radio", ru: "Прямой эфир"),
                artwork: "/assets/stations/am1.png",
                url: "https://music.apple.com/station/ra.978194965",
                isLive: true
            ),
            StationInfo(
                id: "station_hits",
                name: "Apple Music Hits",
                subtitle: AMRLocalization.string("st.hits_sub", en: "Essential Hits", ru: "Главные хиты"),
                artwork: "/assets/stations/hits.png",
                url: "https://music.apple.com/station/ra.1498157166",
                isLive: true
            ),
            StationInfo(id: "station_electronic", name: AMRLocalization.string("st.electronic", en: "Electronic", ru: "Электроника"), subtitle: "Apple Music Radio", artwork: "/assets/stations/electronic.png"),
            StationInfo(id: "station_rock", name: AMRLocalization.string("st.rock", en: "Rock Classics", ru: "Классика рока"), subtitle: "Apple Music Radio", artwork: "/assets/stations/rock.png"),
            StationInfo(id: "station_chill", name: AMRLocalization.string("st.chill", en: "Chill & Lo-Fi", ru: "Чилл и лоу-фай"), subtitle: "Apple Music Radio", artwork: "/assets/stations/chill.png"),
            StationInfo(id: "station_pop", name: AMRLocalization.string("st.pop", en: "Pop Hits", ru: "Поп-хиты"), subtitle: "Apple Music Radio", artwork: "/assets/stations/pop.png")
        ]
    }

    private var recentlyPlayedFeedTracks: [TrackInfo] {
        if let rec = session.exploreFeed?.recentlyPlayed, !rec.isEmpty {
            return rec
        }
        return session.exploreFeed?.topSongs ?? []
    }

    private var resolvedGenres: [ExploreGenre] {
        let feedGenres = session.exploreFeed?.genres ?? []
        return feedGenres.isEmpty ? ExploreGenre.defaultGenres : feedGenres
    }

    private var homeSoftwareUpdateBanner: some View {
        let ui = AMRServerSoftwareUpdatePresentation(session: session)

        let actionButtons = HStack(spacing: 8) {
            Button {
                HapticsManager.tap()
                showSystemInfoSheet = true
            } label: {
                Text(AMRLocalization.string("sw_update.btn.details", en: "Details", ru: "Подробнее"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7.5)
                    .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    )
                    .singleLineNoWrap(fixedHorizontal: true)
            }
            .buttonStyle(.plain)

            if ui.showInstallButton {
                Button {
                    HapticsManager.selection()
                    Task { await session.installServerUpdate() }
                } label: {
                    HStack(spacing: 5) {
                        if ui.phase.isInstallingOrRestarting {
                            ProgressView()
                                .controlSize(.small)
                                .tint(Color(red: 0.02, green: 0.13, blue: 0.05))
                        } else {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 11.5, weight: .bold))
                        }
                        Text(
                            AMRLocalization.format(
                                "sw_update.btn.install_ver",
                                en: "Update to v%@",
                                ru: "Обновить до v%@",
                                ui.latestVersion
                            )
                        )
                        .font(.system(size: 12, weight: .bold))
                        .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .foregroundStyle(Color(red: 0.02, green: 0.13, blue: 0.05))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7.5)
                    .background(OLEDTheme.emerald, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.white.opacity(0.35), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .disabled(ui.isBusy)
                .opacity(ui.isBusy ? 0.6 : 1.0)
            }
        }

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(OLEDTheme.emerald.opacity(0.16))
                        .frame(width: 38, height: 38)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(OLEDTheme.emerald.opacity(0.36), lineWidth: 1)
                        )
                        .overlay {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(OLEDTheme.emerald)
                        }

                    Circle()
                        .fill(OLEDTheme.emerald)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color(red: 0.09, green: 0.09, blue: 0.10), lineWidth: 2))
                        .shadow(color: OLEDTheme.emerald.opacity(0.8), radius: 4)
                        .offset(x: 2, y: 2)
                }

                VStack(alignment: .leading, spacing: 4) {
                    WrappingPillsLayout(spacing: 6) {
                        Text(ui.titleText)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color(red: 0.91, green: 1.0, blue: 0.94))
                            .fixedSize(horizontal: false, vertical: true)

                        Text(ui.badgeText)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(red: 0.49, green: 0.95, blue: 0.62))
                            .singleLineNoWrap(fixedHorizontal: true)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(OLEDTheme.emerald.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(OLEDTheme.emerald.opacity(0.40), lineWidth: 0.8)
                            )
                    }

                    Text(ui.compactMetaText)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(red: 0.89, green: 0.99, blue: 0.92).opacity(0.88))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    if ui.showProgress {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.11))
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [OLEDTheme.emerald, OLEDTheme.cyanICE],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(8, geo.size.width * ui.progressFraction))
                                    .animation(.easeOut(duration: 0.22), value: ui.progressFraction)
                            }
                        }
                        .frame(height: 5)
                        .padding(.top, 3)
                    }
                }

                Spacer(minLength: 0)

                if isWide {
                    actionButtons
                }
            }

            if !isWide {
                HStack {
                    Spacer(minLength: 0)
                    actionButtons
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .background(
            LinearGradient(
                colors: [
                    OLEDTheme.emerald.opacity(0.14),
                    Color(red: 0.04, green: 0.52, blue: 1.0).opacity(0.11)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(OLEDTheme.emerald.opacity(0.42), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 12, y: 4)
    }

    private var homeAmpOfflineBanner: some View {
        let brand = session.playerStatus.ampBrandName?.isEmpty == false
            ? session.playerStatus.ampBrandName!
            : AMRLocalization.string("amp.generic_name", en: "Amplifier", ru: "Усилитель")
        let attempt = session.playerStatus.ampReconnectAttempt ?? 0
        let retrySec = session.playerStatus.ampNextRetrySec
        let endpoint = session.playerStatus.ampEndpoint ?? ""
        let reason = session.playerStatus.localizedAmpOfflineReason

        let badgeText: String = {
            if session.isAmpManualReconnectPending {
                return AMRLocalization.string("amp.badge.connecting", en: "CONNECTING…", ru: "ПОДКЛЮЧЕНИЕ…")
            }
            if session.playerStatus.ampReconnecting == true && attempt >= 1 {
                return AMRLocalization.format("amp.badge.retry", en: "RETRY #%d", ru: "ПОПЫТКА #%d", attempt)
            }
            if session.playerStatus.ampReconnecting == true {
                return AMRLocalization.string("amp.badge.connecting", en: "CONNECTING…", ru: "ПОДКЛЮЧЕНИЕ…")
            }
            if attempt >= 1 {
                return AMRLocalization.format("amp.badge.retry", en: "RETRY #%d", ru: "ПОПЫТКА #%d", attempt)
            }
            return AMRLocalization.string("amp.badge.offline", en: "OFFLINE", ru: "НЕТ СВЯЗИ")
        }()

        let subtext: String = {
            var lines: [String] = []
            if !endpoint.isEmpty {
                var head = endpoint
                if let retrySec, retrySec > 0 {
                    head += AMRLocalization.format("amp.retry_in", en: " • Retry in %ds", ru: " • Повтор через %d с", retrySec)
                }
                lines.append(head)
            }
            if let reason, !reason.isEmpty {
                lines.append(reason)
            } else {
                lines.append(AMRLocalization.string("amp.offline_default_sub", en: "Volume and power control paused until TCP link is restored.", ru: "Управление громкостью и питанием приостановлено до восстановления TCP-связи."))
            }
            return lines.joined(separator: "\n")
        }()

        return HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(OLEDTheme.crimsonLive)
                .frame(width: 9, height: 9)
                .shadow(color: OLEDTheme.crimsonLive.opacity(0.8), radius: 5)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(brand)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(OLEDTheme.primaryText)
                        .lineLimit(1)

                    Text(badgeText)
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(OLEDTheme.crimsonLive)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(OLEDTheme.crimsonLive.opacity(0.18), in: Capsule())
                }

                Text(subtext)
                    .font(.system(size: 11.5))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Button {
                HapticsManager.tap()
                Task { await session.reconnectAmp() }
            } label: {
                Text(AMRLocalization.string("amp.reconnect_btn", en: "Reconnect", ru: "Переподключить"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.10), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
                    .singleLineNoWrap(fixedHorizontal: true)
            }
            .buttonStyle(.plain)
            .disabled(session.isAmpManualReconnectPending)
            .opacity(session.isAmpManualReconnectPending ? 0.55 : 1.0)
        }
        .padding(14)
        .background(OLEDTheme.crimsonLive.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(OLEDTheme.crimsonLive.opacity(0.35), lineWidth: 1)
        )
    }

    public var body: some View {
        let mediaCardWidth: CGFloat = isWide ? 150 : 130

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 26) {
                // 1. Page Header (`.home-header`)
                HStack(alignment: .center, spacing: 12) {
                    Text(AMRLocalization.string("tab.home", en: "Home", ru: "Главная"))
                        .font(.system(size: 30, weight: .heavy))
                        .tracking(-0.6)
                        .foregroundStyle(OLEDTheme.primaryText)

                    Spacer()

                    if showBrandHeaderLogo {
                        AMRBrandLogoButton(session: session) {
                            showSystemInfoSheet = true
                        }
                    }
                }
                .padding(.top, 4)

                if session.shouldShowServerUpdateIndicator {
                    homeSoftwareUpdateBanner
                }

                if session.isAmpOfflineBannerVisible {
                    homeAmpOfflineBanner
                }

                // 2. Section 1: `Подборка лучших` / `Top Picks` (`#home-hero-section`)
                heroCarouselSection(resolvedHeroCards)

                // 4. Section 2: `Еженедельные миксы ›` / `Weekly Mixes ›` (`#home-mixes-section`)
                if let personalMixes = session.exploreFeed?.personalMixes, !personalMixes.isEmpty {
                    let mixesTitle = AMRLocalization.string("home.weekly_mixes", en: "Weekly Mixes", ru: "Еженедельные миксы")
                    VStack(alignment: .leading, spacing: 12) {
                        shelfHeader(title: mixesTitle, showChevron: true) {
                            sectionGridDest = SectionGridDestination(
                                title: mixesTitle,
                                items: personalMixes.map {
                                    SectionTileItem(
                                        id: $0.stableId,
                                        title: $0.name,
                                        subtitle: $0.curatorName ?? "Apple Music",
                                        artwork: $0.artworkUrl ?? "",
                                        isLive: false,
                                        kind: .playlist($0)
                                    )
                                }
                            )
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 15) {
                                ForEach(personalMixes.prefix(12), id: \.stableId) { mix in
                                    Button {
                                        HapticsManager.tap()
                                        selectedPlaylist = mix
                                    } label: {
                                        pwaMediaSquareCard(
                                            title: mix.name,
                                            subtitle: mix.curatorName ?? "Apple Music",
                                            artwork: mix.artworkUrl ?? "",
                                            id: mix.id ?? "",
                                            url: mix.url ?? "",
                                            itemType: "playlist",
                                            width: mediaCardWidth,
                                            fallbackSymbol: "music.note.list"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button {
                                            Task { await session.playPlaylist(mix) }
                                        } label: {
                                            Label(AMRLocalization.string("common.play", en: "Play", ru: "Слушать"), systemImage: "play.fill")
                                        }
                                        if (session.deviceAuth?.allowLibraryModification ?? true) && !session.isPlaylistInLibrary(mix) {
                                            Button {
                                                Task { await session.addCatalogPlaylistToLibrary(mix) }
                                            } label: {
                                                Label(AMRLocalization.string("playlist.add_lib", en: "Add to Playlists", ru: "В плейлисты"), systemImage: "plus")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 5. Section 3: `Новинки и альбомы ›` / `New Releases & Albums ›` (`#home-albums-section`)
                if !mergedExploreAlbums.isEmpty {
                    let albumsTitle = AMRLocalization.string("home.new_and_albums", en: "New Releases & Albums", ru: "Новинки и альбомы")
                    VStack(alignment: .leading, spacing: 12) {
                        shelfHeader(title: albumsTitle, showChevron: true) {
                            sectionGridDest = SectionGridDestination(
                                title: albumsTitle,
                                items: mergedExploreAlbums.map {
                                    SectionTileItem(
                                        id: $0.id.isEmpty ? "\($0.name)|\($0.artist)" : $0.id,
                                        title: $0.name,
                                        subtitle: $0.artist,
                                        artwork: $0.artwork,
                                        isLive: false,
                                        kind: .album($0)
                                    )
                                }
                            )
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 15) {
                                ForEach(mergedExploreAlbums.prefix(14), id: \.stableId) { album in
                                    Button {
                                        HapticsManager.tap()
                                        selectedAlbum = album
                                    } label: {
                                        pwaMediaSquareCard(
                                            title: album.name,
                                            subtitle: album.artist,
                                            artwork: album.artwork,
                                            id: album.id,
                                            url: album.url ?? "",
                                            itemType: "album",
                                            width: mediaCardWidth,
                                            fallbackSymbol: "square.stack"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .amrAlbumContextMenu(
                                        album: album,
                                        session: session,
                                        onOpenAlbum: { selectedAlbum = album }
                                    )
                                }
                            }
                        }
                    }
                }

                // 6a. `На репите ›` / `On Repeat ›` (`#home-heavy-section`, shown only when populated)
                if let heavy = session.exploreFeed?.heavyRotation, !heavy.isEmpty {
                    let heavyTitle = AMRLocalization.string("home.on_repeat", en: "On Repeat", ru: "На репите")
                    VStack(alignment: .leading, spacing: 12) {
                        shelfHeader(title: heavyTitle, showChevron: heavy.count > 6) {
                            sectionGridDest = SectionGridDestination(
                                title: heavyTitle,
                                items: heavy.enumerated().map { idx, tr in
                                    SectionTileItem(
                                        id: "heavy-\(idx)-\(tr.id)",
                                        title: tr.name,
                                        subtitle: tr.artist,
                                        artwork: tr.artworkUrl,
                                        isLive: false,
                                        kind: .track(tr)
                                    )
                                }
                            )
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 15) {
                                ForEach(Array(heavy.prefix(10).enumerated()), id: \.offset) { _, track in
                                    Button {
                                        HapticsManager.transportAction()
                                        Task { await session.playTrack(track) }
                                    } label: {
                                        pwaMediaSquareCard(
                                            title: track.name,
                                            subtitle: track.artist,
                                            artwork: track.artworkUrl,
                                            id: track.id,
                                            url: track.url ?? "",
                                            itemType: "song",
                                            width: mediaCardWidth,
                                            fallbackSymbol: "music.note"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button {
                                            actionTrack = track
                                        } label: {
                                            Label(AMRLocalization.string("track.actions.title", en: "Track Actions", ru: "Действия с треком"), systemImage: "ellipsis.circle")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 6b. Dynamic Personal Recommendation Rows (`#home-recommendations-container`)
                if let recGroups = session.exploreFeed?.personalRecommendations, !recGroups.isEmpty {
                    ForEach(recGroups) { group in
                        if !group.contents.isEmpty {
                            recommendationGroupSection(group, cardWidth: mediaCardWidth)
                        }
                    }
                }

                // 7. Section 5: `Станции для вас ›` / `Stations for You ›` (2-column multi-row tiled grid on iPhone!)
                if !mergedStations.isEmpty {
                    stationsGridSection
                }

                // 8. Section 6: `Вы недавно слушали ›` / `Recently Played ›` (`#home-recent-section`, square `.media-card` tiles!)
                if !recentlyPlayedFeedTracks.isEmpty {
                    let recTitle = AMRLocalization.string("home.recently_played", en: "Recently Played", ru: "Вы недавно слушали")
                    VStack(alignment: .leading, spacing: 12) {
                        shelfHeader(title: recTitle, showChevron: true) {
                            sectionGridDest = SectionGridDestination(
                                title: recTitle,
                                items: recentlyPlayedFeedTracks.enumerated().map { idx, tr in
                                    SectionTileItem(
                                        id: "rec-\(idx)-\(tr.id)",
                                        title: tr.name,
                                        subtitle: tr.artist,
                                        artwork: tr.artworkUrl,
                                        isLive: false,
                                        kind: .track(tr)
                                    )
                                }
                            )
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 15) {
                                ForEach(Array(recentlyPlayedFeedTracks.prefix(10).enumerated()), id: \.offset) { _, track in
                                    Button {
                                        HapticsManager.transportAction()
                                        Task { await session.playTrack(track) }
                                    } label: {
                                        pwaMediaSquareCard(
                                            title: track.name,
                                            subtitle: track.artist,
                                            artwork: track.artworkUrl,
                                            id: track.id,
                                            url: track.url ?? "",
                                            itemType: "song",
                                            width: mediaCardWidth,
                                            fallbackSymbol: "music.note"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button {
                                            actionTrack = track
                                        } label: {
                                            Label(AMRLocalization.string("track.actions.title", en: "Track Actions", ru: "Действия с треком"), systemImage: "ellipsis.circle")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 9. Section 7: `Жанры и категории` / `Genres & Categories` (`#home-genres-section`)
                genresGridSection
            }
            .padding(.horizontal, isWide ? 20 : 16)
            .padding(.top, isWide ? 16 : 10)
            .padding(.bottom, 24)
        }
        .refreshable {
            await session.refreshExploreFeed()
            await session.refreshCloudCatalogAuth(force: false)
        }
        .amrTabBarScrollClearance(extra: 8)
        .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.30))
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(session: session, album: album, onLaunchSonicBridge: onLaunchSonicBridge)
        }
        .navigationDestination(item: $selectedPlaylist) { playlist in
            PlaylistDetailView(
                session: session,
                playlist: playlist,
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .navigationDestination(item: $sectionGridDest) { dest in
            HomeSectionGridDestinationView(
                session: session,
                dest: dest,
                isWide: isWide,
                onLaunchSonicBridge: onLaunchSonicBridge
            ) { tile, onSelectAlbum, onSelectPlaylist in
                sectionGridTileView(tile, onSelectAlbum: onSelectAlbum, onSelectPlaylist: onSelectPlaylist)
            }
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { selectedAlbum = $0 },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
            .environment(\.openInlineBooklet, nil)
        }
        .sheet(isPresented: $showSystemInfoSheet) {
            AMRSystemInfoSheet(session: session)
        }
    }

    // MARK: - Section 1: Hero Carousel (`#home-hero-carousel`)

    private func heroCarouselSection(_ cards: [ExploreHeroCard]) -> some View {
        let cardSide: CGFloat = isWide ? 260 : 240

        return VStack(alignment: .leading, spacing: 12) {
            Text(AMRLocalization.string("home.top_picks", en: "Top Picks", ru: "Подборка лучших"))
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(OLEDTheme.primaryText)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(cards) { card in
                        VStack(alignment: .leading, spacing: 10) {
                            // Top text header ABOVE square artwork (`.hero-card-header`)
                            VStack(alignment: .leading, spacing: 2) {
                                Text((card.tag.isEmpty ? card.type : card.tag).uppercased())
                                    .font(.system(size: 11, weight: .bold))
                                    .tracking(0.6)
                                    .foregroundStyle(Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255))
                                    .lineLimit(1)

                                Text(card.title)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)

                                Text(card.subtitle.isEmpty ? "Apple Music" : card.subtitle)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color(red: 174 / 255, green: 174 / 255, blue: 178 / 255))
                                    .lineLimit(1)
                            }
                            .frame(minHeight: 52, alignment: .topLeading)

                            // Bottom 1:1 Square Media (`.hero-card-media`) with Animated Plaque + Play Circle
                            ZStack(alignment: .bottomTrailing) {
                                let plaque = AMRAnimatedPlaqueSpec.match(
                                    title: card.title,
                                    subtitle: card.subtitle,
                                    tag: card.tag,
                                    id: card.id,
                                    url: card.url,
                                    artwork: card.artwork,
                                    itemType: card.type
                                )
                                Button {
                                    handleHeroCardBodyTap(card)
                                } label: {
                                    PlaqueOrArtworkView(
                                        spec: plaque,
                                        artworkPath: card.artwork,
                                        transport: session.currentTransport,
                                        cornerRadius: 12,
                                        fallbackSymbol: "waveform.circle.fill"
                                    )
                                    .frame(width: cardSide, height: cardSide)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    HapticsManager.transportAction()
                                    Task { await session.playHeroCard(card) }
                                } label: {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(Color.black)
                                        .offset(x: 1)
                                        .frame(width: 40, height: 40)
                                        .background(Color.white.opacity(0.94), in: Circle())
                                        .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                                }
                                .buttonStyle(.plain)
                                .padding(12)
                                .accessibilityLabel(
                                    AMRLocalization.format("home.play_item_a11y", en: "Play %@", ru: "Слушать %@", card.title)
                                )
                            }
                            .frame(width: cardSide, height: cardSide)
                            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                        }
                        .frame(width: cardSide, alignment: .leading)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func handleHeroCardBodyTap(_ card: ExploreHeroCard) {
        let lowType = card.type.lowercased()
        if lowType == "album" || lowType == "albums" {
            HapticsManager.tap()
            selectedAlbum = AlbumInfo(
                id: card.id,
                name: card.title,
                artist: card.subtitle,
                artwork: card.artwork,
                url: card.url
            )
        } else if lowType == "playlist" || lowType == "playlists" {
            HapticsManager.tap()
            selectedPlaylist = PlaylistInfo(
                name: card.title,
                artworkUrl: card.artwork,
                id: card.id,
                url: card.url,
                curatorName: card.subtitle,
                isLocal: false
            )
        } else {
            HapticsManager.transportAction()
            Task { await session.playHeroCard(card) }
        }
    }

    // MARK: - Recommendations, Stations Grid, Genres & Shared Square Cards

    private func recommendationGroupSection(_ group: PersonalRecommendationGroup, cardWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(group.title)
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(OLEDTheme.primaryText)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 15) {
                    ForEach(group.contents) { item in
                        Button {
                            let low = item.type.lowercased()
                            if low.contains("album") {
                                HapticsManager.tap()
                                selectedAlbum = AlbumInfo(id: item.id, name: item.name, artist: item.subtitle ?? "", artwork: item.artworkUrl ?? "", url: item.url)
                            } else if low.contains("playlist") {
                                HapticsManager.tap()
                                selectedPlaylist = PlaylistInfo(name: item.name, artworkUrl: item.artworkUrl, id: item.id, url: item.url, curatorName: item.subtitle, isLocal: false)
                            } else {
                                HapticsManager.transportAction()
                                Task { await session.playRecommendation(item) }
                            }
                        } label: {
                            pwaMediaSquareCard(
                                title: item.name,
                                subtitle: item.subtitle ?? "",
                                artwork: item.artworkUrl ?? "",
                                id: item.id,
                                url: item.url ?? "",
                                itemType: item.type,
                                width: cardWidth,
                                fallbackSymbol: "sparkles.rectangle.stack"
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var stationsGridSection: some View {
        let stationsTitle = AMRLocalization.string("home.stations_for_you", en: "Stations for You", ru: "Станции для вас")
        let columns: [GridItem] = isWide
            ? [GridItem(.adaptive(minimum: 145, maximum: 185), spacing: 14)]
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

        return VStack(alignment: .leading, spacing: 12) {
            shelfHeader(title: stationsTitle, showChevron: true) {
                sectionGridDest = SectionGridDestination(
                    title: stationsTitle,
                    items: mergedStations.map {
                        SectionTileItem(
                            id: $0.id,
                            title: $0.name,
                            subtitle: $0.subtitle.isEmpty ? "Apple Music Radio" : $0.subtitle,
                            artwork: $0.artwork,
                            isLive: $0.isLive,
                            kind: .station($0)
                        )
                    }
                )
            }

            LazyVGrid(columns: columns, spacing: isWide ? 16 : 14) {
                ForEach(mergedStations.prefix(10)) { station in
                    let plaque = AMRAnimatedPlaqueSpec.match(
                        title: station.name,
                        subtitle: station.subtitle,
                        id: station.id,
                        url: station.url,
                        artwork: station.artwork,
                        itemType: "station"
                    )
                    Button {
                        HapticsManager.transportAction()
                        Task { await session.playStation(station) }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .topLeading) {
                                PlaqueOrArtworkView(
                                    spec: plaque,
                                    artworkPath: station.artwork,
                                    transport: session.currentTransport,
                                    cornerRadius: 10,
                                    fallbackSymbol: "dot.radiowaves.left.and.right"
                                )
                                .aspectRatio(1, contentMode: .fit)

                                if station.isLive {
                                    Text(AMRLocalization.string("badge.live", en: "LIVE", ru: "ЭФИР"))
                                        .font(.system(size: 9, weight: .heavy))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2.5)
                                        .background(Color.black.opacity(0.78), in: Capsule())
                                        .overlay(Capsule().stroke(Color.white.opacity(0.85), lineWidth: 1))
                                        .padding(8)
                                }
                            }

                            Text(station.name)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(OLEDTheme.primaryText)
                                .lineLimit(1)

                            if !station.subtitle.isEmpty {
                                Text(station.subtitle)
                                    .font(.system(size: 12))
                                    .foregroundStyle(OLEDTheme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var genresGridSection: some View {
        let cols: [GridItem] = isWide
            ? [GridItem(.adaptive(minimum: 200, maximum: 260), spacing: 10)]
            : [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

        return VStack(alignment: .leading, spacing: 12) {
            Text(AMRLocalization.string("home.genres", en: "Genres & Categories", ru: "Жанры и категории"))
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(OLEDTheme.primaryText)

            LazyVGrid(columns: cols, spacing: isWide ? 10 : 8) {
                ForEach(resolvedGenres) { genre in
                    Button {
                        HapticsManager.tap()
                        onSelectGenreQuery?(genre.query)
                    } label: {
                        HStack(spacing: 8) {
                            Text(genre.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(OLEDTheme.secondaryText)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 46)
                        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func pwaMediaSquareCard(
        title: String,
        subtitle: String,
        artwork: String,
        id: String,
        url: String,
        itemType: String,
        width: CGFloat,
        fallbackSymbol: String
    ) -> some View {
        let plaque = AMRAnimatedPlaqueSpec.match(
            title: title,
            subtitle: subtitle,
            id: id,
            url: url,
            artwork: artwork,
            itemType: itemType
        )
        return VStack(alignment: .leading, spacing: 6) {
            PlaqueOrArtworkView(
                spec: plaque,
                artworkPath: artwork,
                transport: session.currentTransport,
                cornerRadius: 9,
                fallbackSymbol: fallbackSymbol
            )
            .frame(width: width, height: width)

            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(OLEDTheme.primaryText)
                .lineLimit(1)

            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .lineLimit(1)
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private struct HomeSectionGridDestinationView<TileContent: View>: View {
        let session: AMRSessionStore
        let dest: SectionGridDestination
        let isWide: Bool
        let onLaunchSonicBridge: (String) -> Void
        @ViewBuilder let buildTile: (SectionTileItem, @escaping (AlbumInfo) -> Void, @escaping (PlaylistInfo) -> Void) -> TileContent

        @State private var gridAlbum: AlbumInfo?
        @State private var gridPlaylist: PlaylistInfo?

        var body: some View {
            ScrollView {
                let cols: [GridItem] = isWide
                    ? [GridItem(.adaptive(minimum: 165, maximum: 210), spacing: 18)]
                    : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                LazyVGrid(columns: cols, spacing: 18) {
                    ForEach(dest.items) { tile in
                        buildTile(
                            tile,
                            { gridAlbum = $0 },
                            { gridPlaylist = $0 }
                        )
                    }
                }
                .padding(16)
            }
            .amrTabBarScrollClearance(extra: 16)
            .background(OLEDTheme.canvasBackground.ignoresSafeArea())
            .navigationTitle(dest.title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $gridAlbum) { album in
                AlbumDetailView(session: session, album: album, onLaunchSonicBridge: onLaunchSonicBridge)
            }
            .navigationDestination(item: $gridPlaylist) { playlist in
                PlaylistDetailView(
                    session: session,
                    playlist: playlist,
                    onLaunchSonicBridge: onLaunchSonicBridge
                )
            }
        }
    }

    private func sectionGridTileView(
        _ tile: SectionTileItem,
        onSelectAlbum: ((AlbumInfo) -> Void)? = nil,
        onSelectPlaylist: ((PlaylistInfo) -> Void)? = nil
    ) -> some View {
        let itemTypeStr: String = {
            switch tile.kind {
            case .album: return "album"
            case .playlist: return "playlist"
            case .station: return "station"
            case .track: return "song"
            }
        }()
        let plaque = AMRAnimatedPlaqueSpec.match(
            title: tile.title,
            subtitle: tile.subtitle,
            id: tile.id,
            artwork: tile.artwork,
            itemType: itemTypeStr
        )

        return Button {
            switch tile.kind {
            case .album(let alb):
                HapticsManager.tap()
                if let onSelectAlbum {
                    onSelectAlbum(alb)
                } else {
                    selectedAlbum = alb
                }
            case .playlist(let pl):
                HapticsManager.tap()
                if let onSelectPlaylist {
                    onSelectPlaylist(pl)
                } else {
                    selectedPlaylist = pl
                }
            case .station(let st):
                HapticsManager.transportAction()
                Task { await session.playStation(st) }
            case .track(let tr):
                HapticsManager.transportAction()
                Task { await session.playTrack(tr) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    PlaqueOrArtworkView(
                        spec: plaque,
                        artworkPath: tile.artwork,
                        transport: session.currentTransport,
                        cornerRadius: 12,
                        fallbackSymbol: "music.note"
                    )
                    .aspectRatio(1, contentMode: .fit)

                    if tile.isLive {
                        Text(AMRLocalization.string("badge.live", en: "LIVE", ru: "ЭФИР"))
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.black.opacity(0.78), in: Capsule())
                            .padding(8)
                    }
                }

                Text(tile.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(1)

                Text(tile.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private func shelfHeader(title: String, showChevron: Bool, onMore: @escaping () -> Void) -> some View {
        HStack {
            Button(action: showChevron ? onMore : {}) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(OLEDTheme.primaryText)
                    if showChevron {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(OLEDTheme.secondaryText)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
        }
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
    @State private var localAlbumNav: AlbumInfo?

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

    private var canModifyLibrary: Bool {
        session.deviceAuth?.allowLibraryModification ?? true
    }

    private var isSavedInPlaylists: Bool {
        session.isPlaylistInLibrary(playlist)
    }

    public var body: some View {
        let artworkSize: CGFloat = 136
        let hasSecondaryRow = !tracks.isEmpty || (canModifyLibrary && !isSavedInPlaylists)

        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 14) {
                        let plaque = AMRAnimatedPlaqueSpec.match(
                            title: playlist.name,
                            subtitle: playlist.curatorName ?? "",
                            id: playlist.id ?? "",
                            url: playlist.url ?? "",
                            artwork: playlist.artworkUrl ?? "",
                            itemType: "playlist"
                        )
                        PlaqueOrArtworkView(
                            spec: plaque,
                            artworkPath: playlist.artworkUrl,
                            transport: session.currentTransport,
                            cornerRadius: 14,
                            fallbackSymbol: "music.note.list"
                        )
                        .frame(width: artworkSize, height: artworkSize)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)

                        VStack(alignment: .leading, spacing: 0) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(AMRLocalization.string("playlist.eyebrow", en: "PLAYLIST", ru: "ПЛЕЙЛИСТ"))
                                    .font(.system(size: 10.5, weight: .bold))
                                    .tracking(0.8)
                                    .foregroundStyle(OLEDTheme.secondaryText)

                                Text(playlist.name)
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(OLEDTheme.primaryText)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.88)

                                Text(
                                    AMRLocalization.tracksCount(tracks.isEmpty ? playlist.trackCount : tracks.count)
                                )
                                .font(.system(size: 12.5))
                                .foregroundStyle(OLEDTheme.secondaryText)
                                .lineLimit(1)
                            }

                            Spacer(minLength: 8)

                            // Primary Row: PWA-sized Play & Shuffle capsules flush with bottom edge of artwork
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
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(Color.black)
                                        .frame(maxWidth: 116)
                                        .frame(height: 42)
                                        .background(Color.white, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(AMRLocalization.string("common.play", en: "Play", ru: "Слушать"))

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
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(OLEDTheme.primaryText)
                                        .frame(maxWidth: 116)
                                        .frame(height: 42)
                                        .background(OLEDTheme.surfaceCard, in: Capsule())
                                        .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(AMRLocalization.string("common.shuffle", en: "Shuffle", ru: "Перемешать"))

                                Spacer(minLength: 0)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: artworkSize)
                    }

                    // Secondary Row: Quiet compact utility strip below Play/Shuffle
                    if hasSecondaryRow {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                if !tracks.isEmpty {
                                    Button {
                                        HapticsManager.transportAction()
                                        Task { await session.playTracksNext(tracks, title: playlist.name) }
                                    } label: {
                                        playlistCompactChip(
                                            icon: "text.line.first.and.arrowtriangle.forward",
                                            title: AMRLocalization.string("swipe.next", en: "Next", ru: "Далее")
                                        )
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        HapticsManager.tap()
                                        Task { await session.addTracksToQueue(tracks, title: playlist.name) }
                                    } label: {
                                        playlistCompactChip(
                                            icon: "text.append",
                                            title: AMRLocalization.string("swipe.queue", en: "Queue", ru: "В очередь")
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }

                                if canModifyLibrary && !isSavedInPlaylists {
                                    Button {
                                        HapticsManager.tap()
                                        Task { await session.addCatalogPlaylistToLibrary(playlist, tracks: tracks) }
                                    } label: {
                                        playlistCompactChip(
                                            icon: "plus",
                                            title: AMRLocalization.string("playlist.add_lib", en: "Add to Playlists", ru: "В плейлисты")
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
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
                        showLibraryBadge: !isSavedInPlaylists,
                        showInlineLibraryAction: false,
                        useNativeListSwipe: true,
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
        .navigationDestination(item: $localAlbumNav) { album in
            AlbumDetailView(session: session, album: album, onLaunchSonicBridge: onLaunchSonicBridge)
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { alb in
                    if let onNavigateToAlbum {
                        onNavigateToAlbum(alb)
                    } else {
                        localAlbumNav = alb
                    }
                },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
            .environment(\.openInlineBooklet, nil)
        }
    }

    private func playlistCompactChip(icon: String, title: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
        }
        .foregroundStyle(OLEDTheme.secondaryText)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(Color.white.opacity(0.05), in: Capsule())
        .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 0.8))
        .singleLineNoWrap(fixedHorizontal: true)
    }
}

public struct PlaylistsContentView: View {
    @Bindable var session: AMRSessionStore
    public var isDesktopSplit: Bool
    public var onLaunchSonicBridge: (String) -> Void

    @State private var selectedAlbum: AlbumInfo?
    @State private var selectedPlaylist: PlaylistInfo?
    @State private var playlistPendingDelete: PlaylistInfo?
    @State private var showCreatePlaylistPrompt = false
    @State private var newPlaylistName = ""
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

    private var canModifyLibrary: Bool {
        session.deviceAuth?.allowLibraryModification ?? true
    }

    public var body: some View {
        Group {
            if isDesktopSplit {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        PWASectionHeader(
                            title: AMRLocalization.string("tab.playlists", en: "Playlists", ru: "Плейлисты"),
                            subtitle: AMRLocalization.playlistsCount(session.playlists.count)
                        ) {
                            HStack(spacing: 8) {
                                if canModifyLibrary {
                                    createPlaylistButton
                                }
                                refreshButton
                            }
                        }

                        if session.playlists.isEmpty {
                            ContentUnavailableView(
                                AMRLocalization.string("playlists.empty_title", en: "No Playlists Yet", ru: "Нет плейлистов"),
                                systemImage: "music.note.list",
                                description: Text(
                                    AMRLocalization.string(
                                        "playlists.empty_desc",
                                        en: "Create or sync playlists in Apple Music on your Mac.",
                                        ru: "Создайте или синхронизируйте плейлисты Apple Music на вашем Mac."
                                    )
                                )
                            )
                            .frame(maxWidth: .infinity, minHeight: 280)
                        } else {
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 160, maximum: 205), spacing: 16)],
                                spacing: 20
                            ) {
                                ForEach(session.playlists, id: \.stableId) { playlist in
                                    PlaylistGridCard(
                                        playlist: playlist,
                                        transport: session.currentTransport,
                                        cardWidth: nil,
                                        isWideTypography: true,
                                        onOpen: {
                                            HapticsManager.tap()
                                            selectedPlaylist = playlist
                                        },
                                        onQuickPlay: {
                                            HapticsManager.transportAction()
                                            Task { await session.playPlaylist(playlist) }
                                        },
                                        onDelete: (canModifyLibrary && !playlist.isProtectedSystemPlaylist) ? {
                                            HapticsManager.tap()
                                            playlistPendingDelete = playlist
                                        } : nil
                                    )
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                    }
                    .padding(.bottom, 28)
                }
                .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
                .toolbar(.hidden, for: .navigationBar)
            } else {
                Group {
                    if session.playlists.isEmpty {
                        ScrollView {
                            ContentUnavailableView(
                                AMRLocalization.string("playlists.empty_title", en: "No Playlists Yet", ru: "Нет плейлистов"),
                                systemImage: "music.note.list",
                                description: Text(
                                    AMRLocalization.string(
                                        "playlists.empty_desc",
                                        en: "Create or sync playlists in Apple Music on your Mac.",
                                        ru: "Создайте или синхронизируйте плейлисты Apple Music на вашем Mac."
                                    )
                                )
                            )
                            .padding(.top, 64)
                        }
                    } else {
                        List(session.playlists, id: \.stableId) { playlist in
                            NavigationLink {
                                PlaylistDetailView(
                                    session: session,
                                    playlist: playlist,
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
                                        Text(AMRLocalization.tracksCount(playlist.trackCount))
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
                                            .frame(width: 40, height: 42)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(AMRLocalization.string("playlist.play", en: "Play Playlist", ru: "Слушать плейлист"))
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                if canModifyLibrary && !playlist.isProtectedSystemPlaylist {
                                    Button(role: .destructive) {
                                        playlistPendingDelete = playlist
                                    } label: {
                                        Label(AMRLocalization.string("common.delete", en: "Delete", ru: "Удалить"), systemImage: "trash")
                                    }
                                }
                            }
                            .contextMenu {
                                Button {
                                    Task { await session.playPlaylist(playlist) }
                                } label: {
                                    Label(AMRLocalization.string("playlist.play", en: "Play Playlist", ru: "Слушать плейлист"), systemImage: "play.fill")
                                }
                                Button {
                                    Task { await session.playPlaylist(playlist, shuffle: true) }
                                } label: {
                                    Label(AMRLocalization.string("common.shuffle", en: "Shuffle", ru: "Перемешать"), systemImage: "shuffle")
                                }
                                if canModifyLibrary && !playlist.isProtectedSystemPlaylist {
                                    Button(role: .destructive) {
                                        playlistPendingDelete = playlist
                                    } label: {
                                        Label(AMRLocalization.string("playlist.remove_btn", en: "Delete Playlist", ru: "Удалить плейлист"), systemImage: "trash")
                                    }
                                }
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(OLEDTheme.hairlineBorder)
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                    }
                }
                .amrTabBarScrollClearance(extra: 16)
                .refreshable {
                    await session.refreshPlaylists(force: true)
                }
                .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
                .navigationTitle(AMRLocalization.string("tab.playlists", en: "Playlists", ru: "Плейлисты"))
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    if canModifyLibrary {
                        ToolbarItem(placement: .topBarTrailing) {
                            createPlaylistButton
                        }
                    }
                }
            }
        }
        .navigationDestination(item: $selectedPlaylist) { playlist in
            PlaylistDetailView(
                session: session,
                playlist: playlist,
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(session: session, album: album, onLaunchSonicBridge: onLaunchSonicBridge)
        }
        .confirmationDialog(
            AMRLocalization.format(
                "playlist.confirm_delete",
                en: "Delete playlist “%@” from your Apple Music Library?",
                ru: "Удалить плейлист «%@» из медиатеки Apple Music?",
                playlistPendingDelete?.name ?? ""
            ),
            isPresented: Binding(
                get: { playlistPendingDelete != nil },
                set: { if !$0 { playlistPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("playlist.remove_btn", en: "Delete Playlist", ru: "Удалить плейлист"), role: .destructive) {
                if let target = playlistPendingDelete {
                    playlistPendingDelete = nil
                    Task { await session.removePlaylistFromLibrary(target) }
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {
                playlistPendingDelete = nil
            }
        }
        .alert(
            AMRLocalization.string("playlist.save_queue_title", en: "Save Current Queue as Playlist", ru: "Сохранить очередь в новый плейлист"),
            isPresented: $showCreatePlaylistPrompt
        ) {
            TextField(
                AMRLocalization.string("queue.save_placeholder", en: "Playlist name", ru: "Название плейлиста"),
                text: $newPlaylistName
            )
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
            Button(AMRLocalization.string("common.save", en: "Save", ru: "Сохранить")) {
                let chosen = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !chosen.isEmpty else { return }
                var tracksToSave: [TrackInfo] = []
                tracksToSave.append(contentsOf: session.queue.historyTracks.reversed())
                if let cur = session.playerStatus.track { tracksToSave.append(cur) }
                tracksToSave.append(contentsOf: session.queue.upcomingTracks)
                Task { await session.saveQueueToPlaylist(name: chosen, tracks: tracksToSave) }
            }
        }
    }

    private var createPlaylistButton: some View {
        Button {
            HapticsManager.tap()
            newPlaylistName = session.queue.playlist.isEmpty
                ? AMRLocalization.string("playlist.default_new_name", en: "New Playlist", ru: "Новый плейлист")
                : session.queue.playlist
            showCreatePlaylistPrompt = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(OLEDTheme.primaryText)
                .padding(isDesktopSplit ? 8 : 0)
                .background(isDesktopSplit ? Color.white.opacity(0.08) : Color.clear, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AMRLocalization.string("playlist.create_title", en: "New Playlist", ru: "Новый плейлист"))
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
        .accessibilityLabel(AMRLocalization.string("common.refresh_a11y", en: "Refresh", ru: "Обновить"))
    }
}

// MARK: - Library Content (`#view-library`)

public struct LibraryContentView: View {
    @Bindable var session: AMRSessionStore
    public var isDesktopSplit: Bool
    public var onLaunchSonicBridge: (String) -> Void

    @State private var segment: LibrarySegment
    @State private var filterText: String = ""
    @State private var isRefreshing = false
    @State private var actionTrack: TrackInfo?
    @State private var selectedAlbum: AlbumInfo?
    @State private var selectedAlbumFromTrack: AlbumInfo?
    @State private var selectedArtist: ArtistInfo?
    @State private var artistPendingDelete: ArtistInfo?
    @State private var albumPendingDelete: AlbumInfo?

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

    private var canModifyLibrary: Bool {
        session.deviceAuth?.allowLibraryModification ?? true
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
        .navigationDestination(item: $selectedAlbumFromTrack) { album in
            AlbumDetailView(
                session: session,
                album: album,
                isLibrarySource: false,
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
        .confirmationDialog(
            AMRLocalization.format(
                "artist.confirm_delete",
                en: "Remove all tracks by “%@” from your Apple Music Library?",
                ru: "Удалить все треки «%@» из медиатеки Apple Music?",
                artistPendingDelete?.name ?? ""
            ),
            isPresented: Binding(
                get: { artistPendingDelete != nil },
                set: { if !$0 { artistPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("artist.remove_entity_btn", en: "Remove Artist", ru: "Удалить артиста"), role: .destructive) {
                if let target = artistPendingDelete {
                    artistPendingDelete = nil
                    Task { await session.removeArtistFromLibrary(artist: target.name, id: target.id) }
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {
                artistPendingDelete = nil
            }
        }
        .confirmationDialog(
            AMRLocalization.format(
                "album.confirm_delete",
                en: "Remove album “%@” from your Apple Music Library?",
                ru: "Удалить альбом «%@» из медиатеки Apple Music?",
                albumPendingDelete?.name ?? ""
            ),
            isPresented: Binding(
                get: { albumPendingDelete != nil },
                set: { if !$0 { albumPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("album.remove_btn", en: "Remove from Library", ru: "Удалить из медиатеки"), role: .destructive) {
                if let target = albumPendingDelete {
                    albumPendingDelete = nil
                    Task { await session.removeAlbumFromLibrary(target) }
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {
                albumPendingDelete = nil
            }
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { selectedAlbumFromTrack = $0 },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
            .environment(\.openInlineBooklet, nil)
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
                if resolvedRecentAlbums.isEmpty && resolvedRecentTracks.isEmpty {
                    libraryEmptyRow
                }
                if !resolvedRecentAlbums.isEmpty {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(resolvedRecentAlbums, id: \.stableId) { album in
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
                                    .amrAlbumContextMenu(
                                        album: album,
                                        session: session,
                                        onOpenAlbum: { selectedAlbum = album },
                                        onOpenArtist: { selectedArtist = $0 }
                                    )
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
                                showInlineLibraryAction: true,
                                forceLibrarySavedState: true,
                                useNativeListSwipe: true,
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
                if filteredAlbums.isEmpty {
                    libraryEmptyRow
                }
                ForEach(filteredAlbums, id: \.stableId) { album in
                    HStack(spacing: 12) {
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
                                        .lineLimit(1)
                                    Text(album.artist)
                                        .font(.caption)
                                        .foregroundStyle(OLEDTheme.secondaryText)
                                        .lineLimit(1)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)

                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                    .swipeActions(edge: .trailing) {
                        if canModifyLibrary {
                            Button(role: .destructive) {
                                albumPendingDelete = album
                            } label: {
                                Label(AMRLocalization.string("common.delete", en: "Delete", ru: "Удалить"), systemImage: "trash")
                            }
                        }
                    }
                    .amrAlbumContextMenu(
                        album: album,
                        session: session,
                        onOpenAlbum: { selectedAlbum = album },
                        onOpenArtist: { selectedArtist = $0 }
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(OLEDTheme.hairlineBorder)
                }

            case .artists:
                if filteredArtists.isEmpty {
                    libraryEmptyRow
                }
                ForEach(filteredArtists, id: \.stableId) { artist in
                    HStack(spacing: 10) {
                        Button {
                            HapticsManager.tap()
                            selectedArtist = artist
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(artist.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(OLEDTheme.primaryText)
                                    Text(AMRLocalization.albumsCount(artist.albumCount ?? 0))
                                        .font(.caption)
                                        .foregroundStyle(OLEDTheme.secondaryText)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)

                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                    .swipeActions(edge: .trailing) {
                        if canModifyLibrary {
                            Button(role: .destructive) {
                                artistPendingDelete = artist
                            } label: {
                                Label(AMRLocalization.string("common.delete", en: "Delete", ru: "Удалить"), systemImage: "trash")
                            }
                        }
                    }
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
                        if canModifyLibrary {
                            Button(role: .destructive) {
                                artistPendingDelete = artist
                            } label: {
                                Label(AMRLocalization.string("artist.remove_entity_btn", en: "Remove Artist", ru: "Удалить артиста"), systemImage: "trash")
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(OLEDTheme.hairlineBorder)
                }

            case .songs:
                if filteredSongs.isEmpty {
                    libraryEmptyRow
                }
                ForEach(Array(filteredSongs.enumerated()), id: \.offset) { idx, track in
                    TrackRowView(
                        session: session,
                        track: track,
                        showInlineLibraryAction: true,
                        forceLibrarySavedState: true,
                        useNativeListSwipe: true,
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
                        .foregroundStyle(.black)
                        .padding(9)
                        .background(Color.white, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("common.play", en: "Play", ru: "Слушать"))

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
                .accessibilityLabel(AMRLocalization.string("common.shuffle", en: "Shuffle", ru: "Перемешать"))
            }
        }
    }

    private var libraryEmptyMessage: String {
        let trimmedFilter = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedFilter.isEmpty {
            return AMRLocalization.string("lib.filter_empty", en: "No items match your filter.", ru: "Ничего не найдено по фильтру.")
        }
        return AMRLocalization.string("lib.empty", en: "Your Apple Music library is empty.", ru: "Медиатека Apple Music пуста.")
    }

    private var libraryEmptyRow: some View {
        Text(libraryEmptyMessage)
            .font(.subheadline)
            .foregroundStyle(OLEDTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 28)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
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
        .accessibilityLabel(AMRLocalization.string("common.refresh_a11y", en: "Refresh", ru: "Обновить"))
    }

    @ViewBuilder
    private var desktopLibraryBody: some View {
        switch segment {
        case .recent:
            if resolvedRecentAlbums.isEmpty && resolvedRecentTracks.isEmpty {
                libraryEmptyRow
            } else {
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
            }

        case .artists:
            if filteredArtists.isEmpty {
                libraryEmptyRow
            } else {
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
                            if canModifyLibrary {
                                Button(role: .destructive) {
                                    artistPendingDelete = artist
                                } label: {
                                    Label(AMRLocalization.string("artist.remove_entity_btn", en: "Remove Artist", ru: "Удалить артиста"), systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }

        case .albums:
            if filteredAlbums.isEmpty {
                libraryEmptyRow
            } else {
                desktopAlbumGrid(filteredAlbums)
            }

        case .songs:
            if filteredSongs.isEmpty {
                libraryEmptyRow
            } else {
                desktopTrackList(
                    filteredSongs,
                    queueName: AMRLocalization.string("lib.songs", en: "Songs", ru: "Треки")
                )
            }
        }
    }

    private func desktopAlbumGrid(_ albums: [AlbumInfo]) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 155, maximum: 195), spacing: 16)],
            spacing: 20
        ) {
            ForEach(albums, id: \.stableId) { album in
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
                    if canModifyLibrary {
                        Button(role: .destructive) {
                            albumPendingDelete = album
                        } label: {
                            Label(AMRLocalization.string("album.remove_btn", en: "Remove from Library", ru: "Удалить из медиатеки"), systemImage: "trash")
                        }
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
                    showInlineLibraryAction: true,
                    forceLibrarySavedState: true,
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

// MARK: - Queue Content (`#view-queue`)

public struct QueueContentView: View {
    @Bindable var session: AMRSessionStore
    public var isDesktopSplit: Bool
    public var onLaunchSonicBridge: (String) -> Void

    @State private var actionTrack: TrackInfo?
    @State private var selectedAlbum: AlbumInfo?
    @State private var selectedArtist: ArtistInfo?
    @State private var isReorderingQueue = false
    @State private var showSavePrompt = false
    @State private var showSleepTimer = false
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
        let raw: [TrackInfo]
        if !session.queue.upcomingTracks.isEmpty {
            raw = session.queue.upcomingTracks
        } else {
            let idx = session.queue.currentIndex
            if idx + 1 < session.queue.tracks.count {
                raw = Array(session.queue.tracks[(idx + 1)...])
            } else {
                raw = []
            }
        }
        if let current = resolvedCurrentTrack,
           let first = raw.first,
           ((!current.id.isEmpty && first.id == current.id)
            || (first.name.caseInsensitiveCompare(current.name) == .orderedSame
                && first.artist.caseInsensitiveCompare(current.artist) == .orderedSame)) {
            return Array(raw.dropFirst())
        }
        return raw
    }

    private var visibleHistoryTracks: [TrackInfo] {
        resolvedHistoryTracks
    }

    private var isQueueEmpty: Bool {
        resolvedHistoryTracks.isEmpty && resolvedCurrentTrack == nil && resolvedUpcomingTracks.isEmpty
    }

    // Matches PWA `app.js:8341`: `[...historyChrono, current, ...upcoming]`
    private var allSaveableTracks: [TrackInfo] {
        var result: [TrackInfo] = []
        result.append(contentsOf: resolvedHistoryTracks.reversed())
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
                            Button {
                                HapticsManager.transportAction()
                                Task { await session.toggleStopAfterCurrent() }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: session.stopAfterCurrent ? "stop.circle.fill" : "stop.circle")
                                        .font(.system(size: 12, weight: .semibold))
                                    Text(AMRLocalization.string("queue.stop_after_short", en: "Stop After", ru: "После трека"))
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                .foregroundStyle(session.stopAfterCurrent ? OLEDTheme.amberWarn : OLEDTheme.primaryText)
                                .singleLineNoWrap(fixedHorizontal: true)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(session.stopAfterCurrent ? OLEDTheme.amberWarn.opacity(0.18) : Color.white.opacity(0.08), in: Capsule())
                                .overlay(Capsule().stroke(session.stopAfterCurrent ? OLEDTheme.amberWarn.opacity(0.45) : OLEDTheme.hairlineBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)

                            if (session.deviceAuth?.allowLibraryModification ?? true) && !allSaveableTracks.isEmpty {
                                Button {
                                    HapticsManager.tap()
                                    prepareSaveQueuePrompt()
                                } label: {
                                    Text(AMRLocalization.string("queue.save_pwa", en: "+ To Playlist", ru: "+ В плейлист"))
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
                                    Text(AMRLocalization.string("queue.clear_short", en: "Clear", ru: "Очистить"))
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
                Group {
                    if isQueueEmpty {
                        ScrollView {
                            ContentUnavailableView(
                                AMRLocalization.string("queue.empty_title", en: "Queue Is Empty", ru: "Очередь пуста"),
                                systemImage: "music.note.list",
                                description: Text(AMRLocalization.string("queue.empty_desc", en: "Add tracks or albums to start playback.", ru: "Добавьте треки или альбомы для воспроизведения."))
                            )
                            .padding(.top, 64)
                        }
                        .amrTabBarScrollClearance(extra: 16)
                    } else {
                        queueList
                    }
                }
                .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
                .navigationTitle(AMRLocalization.string("tab.queue", en: "Queue", ru: "Очередь"))
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            HapticsManager.tap()
                            showSleepTimer = true
                        } label: {
                            Image(systemName: session.sleepTimerMode.isActive ? "moon.zzz.fill" : "moon.zzz")
                                .foregroundStyle(session.sleepTimerMode.isActive ? OLEDTheme.amberWarn : OLEDTheme.primaryText)
                        }
                        .accessibilityLabel(AMRLocalization.string("sleep.title", en: "Sleep Timer", ru: "Таймер сна"))
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button {
                                HapticsManager.transportAction()
                                Task { await session.toggleStopAfterCurrent() }
                            } label: {
                                Label(
                                    session.stopAfterCurrent
                                        ? AMRLocalization.string("track.action.cancel_stop_after", en: "Cancel Stop After Track", ru: "Отменить стоп после трека")
                                        : AMRLocalization.string("track.action.stop_after", en: "Stop After Current Track", ru: "Остановить после трека"),
                                    systemImage: session.stopAfterCurrent ? "checkmark.circle.fill" : "stop.circle"
                                )
                            }

                            if (session.deviceAuth?.allowLibraryModification ?? true) && !allSaveableTracks.isEmpty {
                                Button {
                                    HapticsManager.tap()
                                    prepareSaveQueuePrompt()
                                } label: {
                                    Label(
                                        AMRLocalization.string("queue.save_title", en: "Save Queue to Playlist", ru: "Сохранить очередь как плейлист"),
                                        systemImage: "music.badge.plus"
                                    )
                                }
                            }

                            if !resolvedUpcomingTracks.isEmpty {
                                Divider()
                                Button(role: .destructive) {
                                    HapticsManager.tap()
                                    Task { await session.clearQueue() }
                                } label: {
                                    Label(
                                        AMRLocalization.string("queue.clear_short", en: "Clear Queue", ru: "Очистить очередь"),
                                        systemImage: "trash"
                                    )
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .foregroundStyle(session.stopAfterCurrent ? OLEDTheme.amberWarn : OLEDTheme.primaryText)
                        }
                        .accessibilityLabel(AMRLocalization.string("queue.menu_a11y", en: "Queue Options", ru: "Действия очереди"))
                    }
                }
            }
        }
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(session: session, album: album, onLaunchSonicBridge: onLaunchSonicBridge)
        }
        .navigationDestination(item: $selectedArtist) { artist in
            ArtistDetailView(session: session, artist: artist, initialSource: "catalog", onLaunchSonicBridge: onLaunchSonicBridge)
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { selectedAlbum = $0 },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
            .environment(\.openInlineBooklet, nil)
        }
        .sheet(isPresented: $showSleepTimer) {
            SleepTimerSheetView(session: session)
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
            savePlaylistName = AMRLocalization.string("queue.default_saved_name", en: "Saved Queue", ru: "Сохранённая очередь")
        }
        showSavePrompt = true
    }

    private var queueList: some View {
        let horizPad: CGFloat = isDesktopSplit ? 20 : 16
        let upcomingOffsetInStore: Int = {
            if !session.queue.upcomingTracks.isEmpty,
               session.queue.upcomingTracks.count == resolvedUpcomingTracks.count + 1 {
                return 1
            }
            return 0
        }()

        return ScrollViewReader { scrollProxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    if !resolvedHistoryTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            queueSectionHeader(
                                title: AMRLocalization.string("queue.section.history", en: "Previous", ru: "Предыдущие"),
                                count: resolvedHistoryTracks.count
                            )
                            .padding(.horizontal, horizPad)

                            VStack(spacing: 0) {
                                ForEach(Array(visibleHistoryTracks.enumerated()), id: \.offset) { idx, track in
                                    queueTrackRow(
                                        track: track,
                                        indexLabel: nil,
                                        upcomingIndex: nil,
                                        isCurrent: false,
                                        dimmed: true,
                                        isDragged: false,
                                        dragHandle: nil
                                    ) {
                                        HapticsManager.transportAction()
                                        Task { await session.playHistoryIndex(idx) }
                                    }
                                    .padding(.horizontal, horizPad)

                                    if idx < visibleHistoryTracks.count - 1 {
                                        Divider()
                                            .background(OLEDTheme.hairlineBorder)
                                            .padding(.leading, horizPad + 56)
                                    }
                                }
                            }
                        }
                    }

                    if let current = resolvedCurrentTrack {
                        VStack(alignment: .leading, spacing: 8) {
                            queueSectionHeader(
                                title: AMRLocalization.string("queue.section.now", en: "Now Playing", ru: "Сейчас играет"),
                                count: nil
                            )
                            .padding(.horizontal, horizPad)

                            queueTrackRow(
                                track: current,
                                indexLabel: nil,
                                upcomingIndex: nil,
                                isCurrent: true,
                                dimmed: false,
                                isDragged: false,
                                dragHandle: nil
                            ) {}
                            .padding(.horizontal, horizPad)
                            .background(Color.white.opacity(0.05))
                        }
                    }

                    if !resolvedUpcomingTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            queueSectionHeader(
                                title: AMRLocalization.string("queue.section.upcoming", en: "Up Next in Queue", ru: "Далее в очереди"),
                                count: resolvedUpcomingTracks.count
                            )
                            .padding(.horizontal, horizPad)

                            AMRReorderableUpcomingStack(
                                tracks: resolvedUpcomingTracks,
                                spacing: 6,
                                coordinateSpaceName: "amrMainQueueReorderSpace",
                                scrollProxy: scrollProxy,
                                isReordering: $isReorderingQueue,
                                onDragActiveChanged: { active in
                                    session.setQueueDragActive(active)
                                },
                                onMove: { fromIdx, toIdx in
                                    session.commitQueueMoveOptimistically(
                                        from: fromIdx + upcomingOffsetInStore,
                                        to: toIdx + upcomingOffsetInStore
                                    )
                                }
                            ) { upcomingIdx, track, isDragged, gripHandle in
                                let storeIdx = upcomingIdx + upcomingOffsetInStore
                                AMRSwipeActionRow(
                                    leadingPrimary: upcomingIdx > 0 ? AMRSwipeRowAction(
                                        systemImage: "text.line.first.and.arrowtriangle.forward",
                                        title: AMRLocalization.string("swipe.next", en: "Next", ru: "Далее"),
                                        tint: OLEDTheme.cyanICE
                                    ) {
                                        session.commitQueueMoveOptimistically(from: storeIdx, to: upcomingOffsetInStore)
                                    } : nil,
                                    trailingAction: AMRSwipeRowAction(
                                        systemImage: "trash",
                                        title: AMRLocalization.string("common.delete", en: "Remove", ru: "Удалить"),
                                        tint: OLEDTheme.crimsonLive
                                    ) {
                                        Task { await session.removeQueueIndex(storeIdx) }
                                    },
                                    isDisabled: isReorderingQueue || isDragged,
                                    cornerRadius: 12
                                ) {
                                    queueTrackRow(
                                        track: track,
                                        indexLabel: String(format: "%02d", upcomingIdx + 1),
                                        upcomingIndex: storeIdx,
                                        isCurrent: false,
                                        dimmed: false,
                                        isDragged: isDragged,
                                        dragHandle: gripHandle
                                    ) {
                                        guard !isReorderingQueue else { return }
                                        HapticsManager.transportAction()
                                        Task { await session.playQueueIndex(storeIdx) }
                                    }
                                    .padding(.horizontal, 12)
                                    .background(
                                        isDragged
                                            ? OLEDTheme.surfaceElevated
                                            : Color.white.opacity(0.03),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(
                                                isDragged ? OLEDTheme.cyanICE.opacity(0.65) : OLEDTheme.hairlineBorder,
                                                lineWidth: isDragged ? 1.2 : 0.8
                                            )
                                    )
                                }
                                .amrTrackContextMenu(
                                    track: track,
                                    session: session,
                                    onPlayNow: { Task { await session.playQueueIndex(storeIdx) } },
                                    onGoToAlbum: track.album.isEmpty ? nil : {
                                        selectedAlbum = AlbumInfo(id: track.extractedCatalogAlbumId ?? "", name: track.album, artist: track.artist, artwork: track.resolvedArtworkPath)
                                    },
                                    onGoToArtist: track.artist.isEmpty ? nil : {
                                        selectedArtist = ArtistInfo(name: track.artist, artwork: track.resolvedArtworkPath)
                                    },
                                    onLaunchSonicBridge: onLaunchSonicBridge,
                                    onRemoveFromQueue: { Task { await session.removeQueueIndex(storeIdx) } },
                                    onMoreActions: { actionTrack = track }
                                )
                            }
                            .padding(.horizontal, max(10, horizPad - 6))
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .scrollDisabled(isReorderingQueue)
            .amrTabBarScrollClearance(extra: 16)
        }
    }

    private func queueSectionHeader(title: String, count: Int?) -> some View {
        HStack(spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(OLEDTheme.secondaryText)
            if let count {
                Text(verbatim: "\(count)")
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(OLEDTheme.tertiaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.07), in: Capsule())
            }
        }
    }

    private func queueTrackRow(
        track: TrackInfo,
        indexLabel: String?,
        upcomingIndex: Int?,
        isCurrent: Bool,
        dimmed: Bool,
        isDragged: Bool,
        dragHandle: AnyView?,
        onTap: @escaping () -> Void
    ) -> some View {
        HStack(spacing: isDesktopSplit ? 12 : 10) {
            Button(action: onTap) {
                HStack(spacing: isDesktopSplit ? 12 : 10) {
                    if isDesktopSplit || indexLabel != nil || isCurrent {
                        Group {
                            if isCurrent {
                                Image(systemName: "waveform")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(isDesktopSplit ? OLEDTheme.crimsonLive : OLEDTheme.emerald)
                            } else if let indexLabel {
                                Text(indexLabel)
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundStyle(isDragged ? OLEDTheme.cyanICE : OLEDTheme.tertiaryText)
                            } else {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 12))
                                    .foregroundStyle(OLEDTheme.tertiaryText)
                            }
                        }
                        .frame(width: 22, alignment: .center)
                    }

                    ArtworkImageView(
                        artworkPath: track.resolvedArtworkPath,
                        transport: session.currentTransport,
                        cornerRadius: 8,
                        trackSignature: track.canonicalTrackSignature
                    )
                    .frame(width: 44, height: 44)
                    .opacity(dimmed ? 0.78 : 1.0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Button(action: onTap) {
                        Text(track.name)
                            .font(.system(size: isDesktopSplit ? 14 : 15, weight: isCurrent ? .bold : .medium))
                            .foregroundStyle(isCurrent && isDesktopSplit ? OLEDTheme.crimsonLive : OLEDTheme.primaryText)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    if isCurrent && session.stopAfterCurrent {
                        Button {
                            HapticsManager.tap()
                            Task { await session.toggleStopAfterCurrent(false) }
                        } label: {
                            Text(AMRLocalization.string("queue.stop_after_badge_compact", en: "⏸ Stop After", ru: "⏸ После трека"))
                                .font(.system(size: 9.5, weight: .heavy))
                                .foregroundStyle(OLEDTheme.amberWarn)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(OLEDTheme.amberWarn.opacity(0.16), in: Capsule())
                                .overlay(Capsule().stroke(OLEDTheme.amberWarn.opacity(0.38), lineWidth: 1))
                                .singleLineNoWrap(fixedHorizontal: true)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        guard !isReorderingQueue else { return }
                        HapticsManager.tap()
                        selectedArtist = ArtistInfo(
                            name: track.artist.trimmingCharacters(in: .whitespacesAndNewlines),
                            artwork: track.resolvedArtworkPath
                        )
                    } label: {
                        Text(isDesktopSplit && !track.album.isEmpty ? "\(track.artist) — \(track.album)" : track.artist)
                            .font(.system(size: isDesktopSplit ? 12.5 : 12))
                            .foregroundStyle(isCurrent && !isDesktopSplit ? OLEDTheme.emerald : OLEDTheme.secondaryText)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isDesktopSplit, track.duration > 0 {
                Text(track.formattedDuration)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(OLEDTheme.tertiaryText)
            }

            Button {
                HapticsManager.tap()
                actionTrack = track
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .frame(width: 38, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AMRLocalization.string("track.actions.title", en: "Track Actions", ru: "Действия с треком"))

            if let dragHandle {
                dragHandle
            }
        }
        .padding(.vertical, isDesktopSplit ? 8 : 7)
    }
}

// MARK: - Shared Helpers

public struct TrackRowView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var session: AMRSessionStore
    public let track: TrackInfo
    public var showLibraryBadge: Bool
    public var showInlineLibraryAction: Bool
    public var forceLibrarySavedState: Bool
    public var useNativeListSwipe: Bool
    public var onPlay: (() -> Void)?
    public let onActions: () -> Void

    @State private var showRemoveConfirm = false

    public init(
        session: AMRSessionStore,
        track: TrackInfo,
        showLibraryBadge: Bool = false,
        showInlineLibraryAction: Bool = true,
        forceLibrarySavedState: Bool = false,
        useNativeListSwipe: Bool = false,
        onPlay: (() -> Void)? = nil,
        onActions: @escaping () -> Void
    ) {
        self.session = session
        self.track = track
        self.showLibraryBadge = showLibraryBadge
        self.showInlineLibraryAction = showInlineLibraryAction
        self.forceLibrarySavedState = forceLibrarySavedState
        self.useNativeListSwipe = useNativeListSwipe
        self.onPlay = onPlay
        self.onActions = onActions
    }

    private var isWide: Bool { horizontalSizeClass == .regular }
    private var canModifyLibrary: Bool { session.deviceAuth?.allowLibraryModification ?? true }
    private var isSavedInLibrary: Bool {
        forceLibrarySavedState || (track.isLocal == true) || session.isTrackInLibrary(track)
    }

    public var body: some View {
        let isCurrent = session.isCurrentTrack(track)
        let rowContent = HStack(spacing: isWide ? 12 : 10) {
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
                        artworkPath: track.resolvedArtworkPath,
                        transport: session.currentTransport,
                        cornerRadius: 8,
                        trackSignature: track.canonicalTrackSignature
                    )
                    .frame(width: isWide ? 44 : 42, height: isWide ? 44 : 42)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(track.name)
                                .font(.system(size: isWide ? 14 : 15, weight: isCurrent ? .bold : .semibold))
                                .foregroundStyle(OLEDTheme.primaryText)
                                .lineLimit(1)

                            if showLibraryBadge && isSavedInLibrary {
                                Text(AMRLocalization.string("search.badge.library", en: "LIBRARY", ru: "МЕДИАТЕКА"))
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(OLEDTheme.emerald)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(OLEDTheme.emerald.opacity(0.14), in: Capsule())
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " • "))
                            .font(.system(size: isWide ? 12.5 : 12))
                            .foregroundStyle(isCurrent ? OLEDTheme.emerald : OLEDTheme.secondaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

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
                    .frame(width: 38, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AMRLocalization.string("track.actions.title", en: "Track Actions", ru: "Действия с треком"))
        }

        Group {
            if useNativeListSwipe {
                rowContent
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            HapticsManager.transportAction()
                            Task { await session.playNextInQueue(track) }
                        } label: {
                            Label(AMRLocalization.string("swipe.next", en: "Play Next", ru: "Далее"), systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        .tint(OLEDTheme.cyanICE)

                        Button {
                            HapticsManager.tap()
                            Task { await session.addTrackToQueue(track) }
                        } label: {
                            Label(AMRLocalization.string("swipe.queue", en: "Queue", ru: "В очередь"), systemImage: "text.append")
                        }
                        .tint(OLEDTheme.emerald)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if canModifyLibrary {
                            if isSavedInLibrary {
                                Button(role: .destructive) {
                                    HapticsManager.tap()
                                    showRemoveConfirm = true
                                } label: {
                                    Label(AMRLocalization.string("common.delete", en: "Remove", ru: "Удалить"), systemImage: "trash")
                                }
                            } else {
                                Button {
                                    HapticsManager.tap()
                                    Task { await session.addToLibrary(track) }
                                } label: {
                                    Label(AMRLocalization.string("swipe.library", en: "Library", ru: "Медиатека"), systemImage: "plus.circle")
                                }
                                .tint(OLEDTheme.brandPink)
                            }
                        }
                    }
            } else {
                AMRSwipeActionRow(
                    leadingPrimary: AMRSwipeRowAction(
                        systemImage: "text.line.first.and.arrowtriangle.forward",
                        title: AMRLocalization.string("swipe.next", en: "Next", ru: "Далее"),
                        tint: OLEDTheme.cyanICE
                    ) {
                        Task { await session.playNextInQueue(track) }
                    },
                    leadingSecondary: AMRSwipeRowAction(
                        systemImage: "text.append",
                        title: AMRLocalization.string("swipe.queue", en: "Queue", ru: "В очередь"),
                        tint: OLEDTheme.emerald
                    ) {
                        Task { await session.addTrackToQueue(track) }
                    },
                    trailingAction: canModifyLibrary ? AMRSwipeRowAction(
                        systemImage: isSavedInLibrary ? "trash" : "plus.circle",
                        title: isSavedInLibrary
                            ? AMRLocalization.string("common.delete", en: "Remove", ru: "Удалить")
                            : AMRLocalization.string("swipe.library", en: "Library", ru: "Медиатека"),
                        tint: isSavedInLibrary ? OLEDTheme.crimsonLive : OLEDTheme.brandPink
                    ) {
                        if isSavedInLibrary {
                            showRemoveConfirm = true
                        } else {
                            Task { await session.addToLibrary(track) }
                        }
                    } : nil
                ) {
                    rowContent
                }
            }
        }
        .amrTrackContextMenu(
            track: track,
            session: session,
            onPlayNow: {
                if let onPlay {
                    onPlay()
                } else {
                    Task { await session.playTrack(track) }
                }
            },
            onMoreActions: onActions
        )
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(OLEDTheme.hairlineBorder)
        .confirmationDialog(
            AMRLocalization.format("track.confirm_delete", en: "Remove “%@” from your Apple Music Library?", ru: "Удалить «%@» из медиатеки Apple Music?", track.name),
            isPresented: $showRemoveConfirm,
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("track.confirm_remove_btn", en: "Remove from Library", ru: "Удалить из медиатеки"), role: .destructive) {
                Task { await session.removeFromLibrary(track) }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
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
    var onOpen: (() -> Void)? = nil
    var onQuickPlay: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let onOpen {
                        Button(action: onOpen) {
                            coverArtwork
                        }
                        .buttonStyle(.plain)
                    } else {
                        coverArtwork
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

            if let onOpen {
                Button(action: onOpen) {
                    metaLabels
                }
                .buttonStyle(.plain)
            } else {
                metaLabels
            }
        }
        .frame(width: cardWidth, alignment: .leading)
        .contextMenu {
            if let onQuickPlay {
                Button(action: onQuickPlay) {
                    Label(AMRLocalization.string("playlist.play", en: "Play Playlist", ru: "Слушать плейлист"), systemImage: "play.fill")
                }
            }
            if let onDelete {
                Button(role: .destructive, action: onDelete) {
                    Label(AMRLocalization.string("playlist.remove_btn", en: "Delete Playlist", ru: "Удалить плейлист"), systemImage: "trash")
                }
            }
        }
    }

    @ViewBuilder
    private var coverArtwork: some View {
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

    private var metaLabels: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(playlist.name)
                .font(.system(size: isWideTypography ? 14 : 12, weight: .semibold))
                .foregroundStyle(OLEDTheme.primaryText)
                .lineLimit(1)

            Text(AMRLocalization.tracksCount(playlist.trackCount))
                .font(.system(size: isWideTypography ? 12 : 11))
                .foregroundStyle(OLEDTheme.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                Text(AMRLocalization.albumsCount(artist.albumCount ?? 0))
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
