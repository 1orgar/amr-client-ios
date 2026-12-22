import AMRKit
import SwiftUI

/// PWA-faithful Search, AI Prompt Curator, Sonic Bridge Builder, and scoped catalog results
/// (`Все`, `✨ AI Подбор`, `🌉 Sonic Bridge`, `Песни`, `Альбомы`, `Плейлисты`, `Артисты`).
public struct SearchAndAIContentView: View {
    @Bindable var session: AMRSessionStore
    @Binding var searchText: String
    @Binding var bridgeFromQuery: String
    public var bridgeTriggerToken: Int
    public var genreTriggerToken: Int
    public var initialQuery: String?
    public var isDesktopSplit: Bool

    @State private var scope: SearchScope = .all
    @State private var bridgeToQuery: String = ""
    @State private var bridgeSteps: Int = 12
    @State private var searchResults: SearchResponse?
    @State private var accumulatedSongs: [TrackInfo] = []
    @State private var aiResult: AICurateResult?
    @State private var bridgeResult: SonicBridgeResult?
    @State private var requestCounter = 1
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var promptRotationSeed = 0
    @State private var savedPlaylistKey: String?
    @State private var debounceTask: Task<Void, Never>?
    @State private var actionTrack: TrackInfo?
    @State private var selectedAlbum: AlbumInfo?
    @State private var selectedPlaylist: PlaylistInfo?
    @State private var selectedArtist: ArtistInfo?
    @State private var didApplyInitialQuery = false
    @State private var lastHandledBridgeToken = 0
    @State private var lastHandledGenreToken = 0

    public init(
        session: AMRSessionStore,
        searchText: Binding<String>,
        bridgeFromQuery: Binding<String>,
        bridgeTriggerToken: Int = 0,
        genreTriggerToken: Int = 0,
        initialQuery: String? = nil,
        isDesktopSplit: Bool = false
    ) {
        self.session = session
        _searchText = searchText
        _bridgeFromQuery = bridgeFromQuery
        self.bridgeTriggerToken = bridgeTriggerToken
        self.genreTriggerToken = genreTriggerToken
        self.initialQuery = initialQuery
        self.isDesktopSplit = isDesktopSplit
    }

    private enum SearchScope: String, CaseIterable, Identifiable {
        case all
        case ai
        case bridge
        case songs
        case albums
        case playlists
        case artists

        var id: String { rawValue }

        var localizedTitle: String {
            switch self {
            case .all: return AMRLocalization.string("search.scope.all", en: "All", ru: "Все")
            case .ai: return AMRLocalization.string("search.scope.ai", en: "✨ AI Mix", ru: "✨ ИИ-подбор")
            case .bridge: return "🌉 Sonic Bridge"
            case .songs: return AMRLocalization.string("search.scope.songs", en: "Songs", ru: "Песни")
            case .albums: return AMRLocalization.string("search.albums", en: "Albums", ru: "Альбомы")
            case .playlists: return AMRLocalization.string("search.playlists", en: "Playlists", ru: "Плейлисты")
            case .artists: return AMRLocalization.string("search.scope.artists", en: "Artists", ru: "Артисты")
            }
        }
    }

    private var availableScopes: [SearchScope] {
        if session.isAICuratorEnabled {
            return SearchScope.allCases
        }
        return [.all, .songs, .albums, .playlists, .artists]
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchPromptPlaceholder: String {
        switch scope {
        case .bridge:
            return AMRLocalization.string(
                "search.prompt.bridge",
                en: "Point A -> Point B (or fill route below)...",
                ru: "Точка А → Точка Б (или маршрут ниже)..."
            )
        case .ai:
            return AMRLocalization.string(
                "search.prompt.ai",
                en: "Describe mood, soundstage, era or instruments...",
                ru: "Опишите настроение, сцену или инструменты..."
            )
        default:
            return AMRLocalization.string(
                "search.prompt.catalog",
                en: "Search in Apple Music & Library...",
                ru: "Поиск в Apple Music и медиатеке..."
            )
        }
    }

    private var desktopSearchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(OLEDTheme.secondaryText)

            TextField(searchPromptPlaceholder, text: $searchText)
                .font(.system(size: 14))
                .foregroundStyle(OLEDTheme.primaryText)
                .tint(OLEDTheme.crimsonLive)
                .submitLabel(.search)
                .onSubmit {
                    handleSearchSubmit()
                }

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(OLEDTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                if isDesktopSplit {
                    PWASectionHeader(
                        title: AMRLocalization.string("tab.search", en: "Search", ru: "Поиск"),
                        horizontalPadding: 0,
                        topPadding: 0,
                        bottomPadding: 0
                    )

                    desktopSearchField
                }

                scopeFilterBar

                mainContent
            }
            .padding(.horizontal, isDesktopSplit ? 20 : 16)
            .padding(.top, isDesktopSplit ? 16 : 8)
            .padding(.bottom, 24)
        }
        .amrTabBarScrollClearance(extra: 8)
        .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
        .modifier(
            SearchNavigationChromeModifier(
                isDesktopSplit: isDesktopSplit,
                searchText: $searchText,
                prompt: searchPromptPlaceholder,
                onSubmit: handleSearchSubmit
            )
        )
        .onChange(of: searchText) { _, newValue in
            handleSearchTextChanged(newValue)
        }
        .onChange(of: bridgeTriggerToken, initial: true) { _, newValue in
            if newValue > 0 && newValue != lastHandledBridgeToken && session.isAICuratorEnabled {
                lastHandledBridgeToken = newValue
                selectedAlbum = nil
                selectedPlaylist = nil
                selectedArtist = nil
                scope = .bridge
            }
        }
        .onChange(of: genreTriggerToken, initial: true) { _, newValue in
            if newValue > 0 && newValue != lastHandledGenreToken {
                lastHandledGenreToken = newValue
                selectedAlbum = nil
                selectedPlaylist = nil
                selectedArtist = nil
                scope = .all
                runSearch(offset: 0)
            }
        }
        .onDisappear {
            debounceTask?.cancel()
            debounceTask = nil
        }
        .onChange(of: session.isAICuratorEnabled) { _, enabled in
            if !enabled && (scope == .ai || scope == .bridge) {
                scope = .all
            }
        }
        .task {
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--search-scope-bridge") {
                scope = .bridge
                if bridgeFromQuery.isEmpty {
                    bridgeFromQuery = "Acoustic Jazz"
                }
                if bridgeToQuery.isEmpty {
                    bridgeToQuery = "Daft Punk — Veridis Quo"
                }
                return
            }
#endif
            if !didApplyInitialQuery, let initialQuery, !initialQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                didApplyInitialQuery = true
                searchText = initialQuery
                runSearch(offset: 0)
            }
        }
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(
                session: session,
                album: album,
                onLaunchSonicBridge: { seed in
                    selectedAlbum = nil
                    bridgeFromQuery = seed
                    if session.isAICuratorEnabled {
                        scope = .bridge
                    }
                }
            )
        }
        .navigationDestination(item: $selectedPlaylist) { playlist in
            PlaylistDetailView(
                session: session,
                playlist: playlist,
                onLaunchSonicBridge: { seed in
                    selectedPlaylist = nil
                    bridgeFromQuery = seed
                    if session.isAICuratorEnabled {
                        scope = .bridge
                    }
                }
            )
        }
        .navigationDestination(item: $selectedArtist) { artist in
            ArtistDetailView(
                session: session,
                artist: artist,
                initialSource: "catalog",
                onLaunchSonicBridge: { seed in
                    selectedArtist = nil
                    bridgeFromQuery = seed
                    if session.isAICuratorEnabled {
                        scope = .bridge
                    }
                }
            )
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { selectedAlbum = $0 },
                onLaunchSonicBridge: { seed in
                    bridgeFromQuery = seed
                    if session.isAICuratorEnabled {
                        scope = .bridge
                    }
                }
            )
            .environment(\.openInlineBooklet, nil)
        }
    }

    // MARK: - Scope Filter Bar

    private var scopeFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableScopes) { chip in
                    let isSelected = (scope == chip)
                    Button {
                        guard scope != chip else { return }
                        HapticsManager.selection()
                        scope = chip
                        onScopeChanged(to: chip)
                    } label: {
                        Text(chip.localizedTitle)
                            .singleLineNoWrap(fixedHorizontal: true)
                            .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? OLEDTheme.canvasBackground : OLEDTheme.secondaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isSelected ? OLEDTheme.primaryText : OLEDTheme.surfaceCard)
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .stroke(isSelected ? OLEDTheme.primaryText : OLEDTheme.hairlineBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Main Content Switcher

    @ViewBuilder
    private var mainContent: some View {
        if scope == .bridge {
            sonicBridgeSection
        } else if isLoading && searchResults == nil && aiResult == nil {
            loadingBanner(
                scope == .ai
                    ? AMRLocalization.string("search.loading.ai", en: "Curating with Neural Engine...", ru: "Подбор нативным ИИ (Apple Neural Engine)...")
                    : AMRLocalization.string("search.loading.catalog", en: "Searching Apple Music catalog...", ru: "Поиск в каталоге Apple Music...")
            )
        } else if scope == .ai {
            if let aiResult {
                aiCuratedResultsSection(aiResult)
            } else if let errorMessage {
                errorRetryCard(errorMessage) {
                    runAICurate(prompt: trimmedQuery, autoPlay: false)
                }
            } else {
                aiCuratorLandingCard
            }
        } else if !trimmedQuery.isEmpty, let searchResults {
            catalogResultsSection(searchResults)
        } else if !trimmedQuery.isEmpty && isLoading {
            loadingBanner(AMRLocalization.string("search.loading.catalog", en: "Searching Apple Music catalog...", ru: "Поиск в каталоге Apple Music..."))
        } else if !trimmedQuery.isEmpty, let errorMessage {
            errorRetryCard(errorMessage) {
                runSearch(offset: 0)
            }
        } else {
            emptySearchLanding
        }
    }

    @ViewBuilder
    private var emptySearchLanding: some View {
        VStack(alignment: .leading, spacing: 20) {
            if session.isAICuratorEnabled {
                aiCuratorLandingCard
            } else {
                Text(AMRLocalization.string("search.empty_hint", en: "Type a song, album, playlist, or artist name", ru: "Введите название песни, альбома, плейлиста или артиста"))
                    .font(.subheadline)
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
            }

            if !session.catalogCharts.isEmpty {
                catalogChartsCard(session.catalogCharts)
            }
        }
        .task {
            if session.catalogCharts.isEmpty {
                await session.fetchCatalogCharts()
            }
        }
    }

    private func catalogChartsCard(_ charts: [TrackInfo]) -> some View {
        let topSongs = Array(charts.prefix(10))
        let queueTitle = AMRLocalization.string("search.charts_title", en: "Apple Music Top Charts", ru: "Топ-чарты Apple Music")

        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    sectionHeading(queueTitle)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 8)
                    chartsHeaderPills(charts: charts, queueTitle: queueTitle)
                }
                VStack(alignment: .leading, spacing: 8) {
                    sectionHeading(queueTitle)
                    chartsHeaderPills(charts: charts, queueTitle: queueTitle)
                }
            }

            songsListCard(
                topSongs,
                allQueueTracks: charts,
                queueName: queueTitle,
                searchQuery: nil,
                curatorPrompt: nil,
                showLibraryBadge: true
            )
        }
    }

    private func chartsHeaderPills(charts: [TrackInfo], queueTitle: String) -> some View {
        HStack(spacing: 8) {
            actionPill(
                icon: "play.fill",
                title: AMRLocalization.string("search.play_all", en: "Play All", ru: "Слушать"),
                tint: OLEDTheme.crimsonLive
            ) {
                HapticsManager.transportAction()
                Task {
                    await session.playSearchResults(
                        tracks: charts,
                        startIndex: 0,
                        shuffle: false,
                        queueName: queueTitle,
                        query: nil
                    )
                }
            }

            actionPill(
                icon: "text.append",
                title: AMRLocalization.string("queue.add_short", en: "To Queue", ru: "В очередь"),
                tint: OLEDTheme.primaryText
            ) {
                HapticsManager.tap()
                Task { await session.appendTracksToQueue(charts) }
            }
        }
        .fixedSize()
    }

    private func loadingBanner(_ message: String) -> some View {
        HStack(spacing: 12) {
            ProgressView()
                .tint(OLEDTheme.crimsonLive)
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(OLEDTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 36)
    }

    // MARK: - AI Curator Landing Card (Idle State Only)

    private var aiCuratorLandingCard: some View {
        let lang = AMRLocalization.currentLanguageCode
        let pinned = session.aiCuratorSettings?.pinned ?? []
        let displayPrompts = rotatedPromptBatch()

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(verbatim: "✨ APPLE NEURAL ENGINE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.cyanICE)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(OLEDTheme.cyanICE.opacity(0.14), in: Capsule())

                Spacer()

                Button {
                    HapticsManager.selection()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        promptRotationSeed += 1
                    }
                    Task {
                        await session.refreshAIPrompts()
                    }
                } label: {
                    Label(
                        AMRLocalization.string("ai.refresh_prompts", en: "More ideas", ru: "Другие варианты"),
                        systemImage: "arrow.clockwise"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .singleLineNoWrap(fixedHorizontal: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(OLEDTheme.surfaceElevated, in: Capsule())
                    .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(AMRLocalization.string("ai.landing.title", en: "Semantic Search & AI Prompt Curator", ru: "Умный поиск и ИИ-куратор"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(OLEDTheme.primaryText)

                Text(AMRLocalization.string(
                    "ai.landing.desc",
                    en: "Describe a mood, soundstage, era, or instruments — macOS builds a tailored queue from Apple Music.",
                    ru: "Опишите настроение, звуковую сцену, эпоху или инструменты — движок соберёт очередь из Apple Music."
                ))
                .font(.caption)
                .foregroundStyle(OLEDTheme.secondaryText)
            }

            if !pinned.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(AMRLocalization.string("ai.pinned", en: "Pinned Vibes", ru: "Закреплённые"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(OLEDTheme.amberWarn)
                        .textCase(.uppercase)

                    ForEach(pinned) { item in
                        aiPromptRow(item, lang: lang)
                    }
                }
            }

            VStack(spacing: 8) {
                ForEach(displayPrompts) { item in
                    aiPromptRow(item, lang: lang)
                }
            }

            Button {
                HapticsManager.tap()
                scope = .bridge
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AMRLocalization.string("bridge.cta.title", en: "🌉 Sonic Bridge: Musical Route A → B", ru: "🌉 Sonic Bridge: плавный ИИ-маршрут А → Б"))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(OLEDTheme.cyanICE)
                        Text(AMRLocalization.string("bridge.cta.sub", en: "Geodesic transition between any two tracks or artists", ru: "Бесшовный переход от одного трека или артиста к другому"))
                            .font(.caption2)
                            .foregroundStyle(OLEDTheme.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(OLEDTheme.cyanICE)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(OLEDTheme.cyanICE.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(OLEDTheme.cyanICE.opacity(0.28), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private func aiPromptRow(_ item: AIPromptItem, lang: String) -> some View {
        let label = item.localizedLabel(languageCode: lang)
        let prompt = item.localizedPrompt(languageCode: lang)
        let isPinned = isPromptPinned(prompt)

        return HStack(spacing: 8) {
            Button {
                HapticsManager.transportAction()
                scope = .ai
                searchText = prompt
                runAICurate(prompt: prompt, autoPlay: true)
            } label: {
                HStack(spacing: 8) {
                    Text(label)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(OLEDTheme.primaryText)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.vertical, 9)
                .padding(.leading, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if session.isDemoMode || (session.deviceAuth?.allowLibraryModification ?? true) {
                Button {
                    HapticsManager.selection()
                    Task { await session.togglePinAIPrompt(item) }
                } label: {
                    Image(systemName: isPinned ? "star.fill" : "star")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isPinned ? OLEDTheme.amberWarn : OLEDTheme.tertiaryText)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 2)
                .accessibilityLabel(
                    isPinned
                        ? AMRLocalization.string("ai.pinned_btn", en: "Pinned", ru: "В избранном")
                        : AMRLocalization.string("ai.pin_btn", en: "Pin Vibe", ru: "Закрепить")
                )
            }
        }
        .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    // MARK: - Sonic Bridge Section

    private var sonicBridgeSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sonicBridgeBuilderCard(compact: bridgeResult != nil)

            if isLoading {
                loadingBanner(
                    AMRLocalization.string(
                        "bridge.loading",
                        en: "🌉 Computing 512-D Sonic Bridge trajectory...",
                        ru: "🌉 Расчёт 512-D маршрута Sonic Bridge..."
                    )
                )
            } else if let errorMessage {
                errorRetryCard(errorMessage) {
                    runSonicBridge(autoPlay: false)
                }
            } else if let bridgeResult {
                heroSessionCard(
                    badge: "🌉 \(bridgeResult.engine ?? "Sonic Bridge • 512-D SLERP")",
                    title: bridgeResult.title,
                    subtitle: bridgeResult.subtitle,
                    tags: bridgeResult.tags,
                    primaryTitle: AMRLocalization.string("bridge.play", en: "Start Route", ru: "Запустить маршрут"),
                    songs: bridgeResult.songs,
                    playlistSaveName: "🌉 \(bridgeResult.title)",
                    queueName: "🌉 \(bridgeResult.title)",
                    curatorPrompt: nil,
                    pinItem: nil
                )

                if bridgeResult.songs.isEmpty {
                    emptyResultCard(AMRLocalization.string("bridge.empty", en: "No tracks found for this route", ru: "Треки для маршрута не найдены"))
                } else {
                    sectionHeading(AMRLocalization.string("bridge.route_tracks", en: "Trajectory Tracks", ru: "Маршрут перехода"))
                    songsListCard(
                        bridgeResult.songs,
                        queueName: "🌉 \(bridgeResult.title)",
                        searchQuery: nil,
                        curatorPrompt: nil,
                        showStepNumbers: true
                    )
                }
            }
        }
    }

    private func sonicBridgeBuilderCard(compact: Bool) -> some View {
        let hasCurrent = session.playerStatus.track != nil

        return VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "🌉 SONIC BRIDGE • 512-D SLERP GEODESIC")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(OLEDTheme.cyanICE)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(OLEDTheme.cyanICE.opacity(0.14), in: Capsule())

            if !compact {
                Text(AMRLocalization.string("bridge.title", en: "Sonic Bridge: Smooth Musical Route", ru: "Sonic Bridge: плавный ИИ-маршрут"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(OLEDTheme.primaryText)

                Text(AMRLocalization.string(
                    "bridge.desc",
                    en: "Pick Point A and Point B (track, artist or mood) — Neural Engine builds a smooth geodesic path.",
                    ru: "Укажите Точку А и Точку Б (трек, артиста или настроение) для плавного перехода по тембру и темпу."
                ))
                .font(.caption)
                .foregroundStyle(OLEDTheme.secondaryText)
            }

            VStack(spacing: 8) {
                HStack {
                    Text(AMRLocalization.string("bridge.from_label", en: "Point A (From)", ru: "Точка А (откуда)"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(OLEDTheme.secondaryText)
                    Spacer()
                    if hasCurrent {
                        Button {
                            if let cur = session.playerStatus.track {
                                HapticsManager.tap()
                                bridgeFromQuery = cur.artist.isEmpty ? cur.name : "\(cur.artist) — \(cur.name)"
                            }
                        } label: {
                            Text(AMRLocalization.string("bridge.use_current", en: "🎵 Current track", ru: "🎵 Текущий трек"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(OLEDTheme.cyanICE)
                        }
                        .buttonStyle(.plain)
                    }
                }

                TextField(
                    AMRLocalization.string("bridge.from_placeholder", en: "e.g. Miles Davis — Blue in Green", ru: "Напр.: Miles Davis — Blue in Green"),
                    text: $bridgeFromQuery
                )
                .textFieldStyle(.plain)
                .padding(10)
                .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(OLEDTheme.hairlineBorder, lineWidth: 1))

                HStack {
                    Text(AMRLocalization.string("bridge.to_label", en: "Point B (To)", ru: "Точка Б (куда)"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(OLEDTheme.secondaryText)
                    Spacer()
                    Button {
                        HapticsManager.selection()
                        let oldFrom = bridgeFromQuery
                        bridgeFromQuery = bridgeToQuery
                        bridgeToQuery = oldFrom
                    } label: {
                        Label(AMRLocalization.string("bridge.swap", en: "Swap", ru: "Поменять"), systemImage: "arrow.up.arrow.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(OLEDTheme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }

                TextField(
                    AMRLocalization.string("bridge.to_placeholder", en: "e.g. Daft Punk — Veridis Quo", ru: "Напр.: Daft Punk — Veridis Quo"),
                    text: $bridgeToQuery
                )
                .textFieldStyle(.plain)
                .padding(10)
                .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
            }

            HStack(spacing: 8) {
                Text(AMRLocalization.string("bridge.steps", en: "Steps:", ru: "Треков:"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(OLEDTheme.secondaryText)

                ForEach([10, 12, 16], id: \.self) { count in
                    let isSelected = (bridgeSteps == count)
                    Button {
                        HapticsManager.selection()
                        bridgeSteps = count
                    } label: {
                        Text(verbatim: "\(count)")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(isSelected ? OLEDTheme.canvasBackground : OLEDTheme.secondaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(isSelected ? OLEDTheme.cyanICE : OLEDTheme.surfaceElevated, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            let canRunBridge = !bridgeFromQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !bridgeToQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !isLoading

            HStack(spacing: 10) {
                Button {
                    runSonicBridge(autoPlay: false)
                } label: {
                    Label(
                        AMRLocalization.string("bridge.build", en: "Build Route", ru: "Построить"),
                        systemImage: "point.topleft.down.curvedto.point.bottomright.up"
                    )
                    .font(.subheadline.weight(.semibold))
                    .singleLineNoWrap()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(OLEDTheme.cyanICE)
                .foregroundStyle(.black)
                .disabled(!canRunBridge)

                Button {
                    runSonicBridge(autoPlay: true)
                } label: {
                    Label(
                        AMRLocalization.string("bridge.play_now", en: "Play Now", ru: "Включить"),
                        systemImage: "play.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .singleLineNoWrap()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(OLEDTheme.crimsonLive)
                .foregroundStyle(.white)
                .disabled(!canRunBridge)
            }

            if !compact {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.bridgeExamples, id: \.title) { ex in
                            Button {
                                HapticsManager.tap()
                                bridgeFromQuery = ex.from
                                bridgeToQuery = ex.to
                                runSonicBridge(autoPlay: false)
                            } label: {
                                Text(ex.title)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(OLEDTheme.primaryText)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(OLEDTheme.surfaceElevated, in: Capsule())
                                    .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(OLEDTheme.cyanICE.opacity(0.28), lineWidth: 1)
        )
    }

    // MARK: - AI Curated Results Section

    private func aiCuratedResultsSection(_ result: AICurateResult) -> some View {
        let prompt = result.prompt.isEmpty ? trimmedQuery : result.prompt
        let pinCandidate = AIPromptItem(label: "✨ \(result.title)", prompt: prompt)

        return VStack(alignment: .leading, spacing: 18) {
            heroSessionCard(
                badge: "✨ \(result.engine ?? "Apple Neural Engine")",
                title: result.title,
                subtitle: result.subtitle,
                tags: result.tags,
                primaryTitle: AMRLocalization.string("ai.play_mix", en: "Play Mix", ru: "Слушать"),
                songs: result.songs,
                playlistSaveName: "✨ \(result.title)",
                queueName: "✨ \(result.title)",
                curatorPrompt: prompt,
                pinItem: pinCandidate
            )

            if !result.songs.isEmpty {
                sectionHeading(AMRLocalization.string("ai.songs", en: "Curated Tracks", ru: "Треки подборки"))
                songsListCard(
                    result.songs,
                    queueName: "✨ \(result.title)",
                    searchQuery: nil,
                    curatorPrompt: prompt
                )
            }

            if !result.albums.isEmpty {
                sectionHeading(AMRLocalization.string("ai.albums", en: "Recommended Albums", ru: "Рекомендованные альбомы"))
                albumsGrid(result.albums)
            }
        }
    }

    // MARK: - Catalog Search Results (Tracks, Albums, Playlists, Artists)

    @ViewBuilder
    private func catalogResultsSection(_ response: SearchResponse) -> some View {
        let songs = (scope == .all || scope == .songs) ? accumulatedSongs : []
        let albums = (scope == .all || scope == .albums) ? response.albums : []
        let playlists = (scope == .all || scope == .playlists) ? response.playlists : []
        let artists = (scope == .all || scope == .artists) ? response.artists : []

        VStack(alignment: .leading, spacing: 20) {
            if session.isAICuratorEnabled && trimmedQuery.split(whereSeparator: \.isWhitespace).count >= 2 {
                aiSuggestBanner(query: trimmedQuery)
            }

            if songs.isEmpty && albums.isEmpty && playlists.isEmpty && artists.isEmpty {
                emptyResultCard(AMRLocalization.string("search.nothing", en: "Nothing found", ru: "Ничего не найдено"))
            } else {
                if !songs.isEmpty {
                    let songsHeadingTitle = AMRLocalization.string("search.tracks", en: "Songs", ru: "Песни")
                    let songsQueueTitle = AMRLocalization.format("search.queue_prefix", en: "Search: %@", ru: "Поиск: %@", trimmedQuery)

                    VStack(alignment: .leading, spacing: 10) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                sectionHeading(songsHeadingTitle)
                                    .fixedSize(horizontal: true, vertical: false)
                                Spacer(minLength: 8)
                                songsHeaderActionPills(songs: songs, queueName: songsQueueTitle)
                                    .fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 8) {
                                sectionHeading(songsHeadingTitle)
                                songsHeaderActionPills(songs: songs, queueName: songsQueueTitle)
                            }
                        }

                        let previewLimit = 5
                        let displayedSongs = (scope == .all && songs.count > previewLimit)
                            ? Array(songs.prefix(previewLimit))
                            : songs

                        songsListCard(
                            displayedSongs,
                            allQueueTracks: songs,
                            queueName: AMRLocalization.format("search.queue_prefix", en: "Search: %@", ru: "Поиск: %@", trimmedQuery),
                            searchQuery: trimmedQuery,
                            curatorPrompt: nil,
                            showLibraryBadge: true
                        )

                        if scope == .all && (songs.count > previewLimit || response.hasMore) {
                            Button {
                                HapticsManager.selection()
                                scope = .songs
                                runSearch(offset: 0)
                            } label: {
                                HStack {
                                    Text(AMRLocalization.string("search.all_songs", en: "All Songs", ru: "Все песни"))
                                        .font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.bold())
                                        .foregroundStyle(OLEDTheme.tertiaryText)
                                }
                                .foregroundStyle(OLEDTheme.primaryText)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        } else if scope == .songs && response.hasMore {
                            Button {
                                runSearch(offset: songs.count)
                            } label: {
                                Group {
                                    if isLoadingMore {
                                        ProgressView().tint(OLEDTheme.primaryText)
                                    } else {
                                        Text(AMRLocalization.string("search.load_more", en: "Load More", ru: "Загрузить ещё"))
                                            .font(.subheadline.weight(.semibold))
                                    }
                                }
                                .foregroundStyle(OLEDTheme.primaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .disabled(isLoadingMore)
                        }
                    }
                }

                if !albums.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeading(AMRLocalization.string("search.albums", en: "Albums", ru: "Альбомы"))
                        albumsGrid(albums)
                    }
                }

                if !playlists.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeading(AMRLocalization.string("search.playlists", en: "Playlists", ru: "Плейлисты"))
                        playlistsGrid(playlists)
                    }
                }

                if !artists.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        sectionHeading(AMRLocalization.string("search.artists", en: "Artists", ru: "Артисты"))
                        artistsListCard(artists)
                    }
                }
            }
        }
    }

    private func songsHeaderActionPills(songs: [TrackInfo], queueName: String) -> some View {
        WrappingPillsLayout(spacing: 8) {
            actionPill(
                icon: "play.fill",
                title: AMRLocalization.string("search.play_all", en: "Play All", ru: "Слушать"),
                tint: OLEDTheme.crimsonLive
            ) {
                HapticsManager.transportAction()
                Task {
                    await session.playSearchResults(
                        tracks: songs,
                        startIndex: 0,
                        shuffle: false,
                        queueName: queueName,
                        query: trimmedQuery
                    )
                }
            }
            actionPill(
                icon: "shuffle",
                title: AMRLocalization.string("common.shuffle", en: "Shuffle", ru: "Перемешать"),
                tint: OLEDTheme.primaryText
            ) {
                HapticsManager.transportAction()
                Task {
                    await session.playSearchResults(
                        tracks: songs,
                        startIndex: nil,
                        shuffle: true,
                        queueName: queueName,
                        query: trimmedQuery
                    )
                }
            }
            actionPill(
                icon: "text.append",
                title: AMRLocalization.string("queue.add_short", en: "To Queue", ru: "В очередь"),
                tint: OLEDTheme.primaryText
            ) {
                HapticsManager.tap()
                Task { await session.appendTracksToQueue(songs) }
            }
        }
    }

    private func aiSuggestBanner(query: String) -> some View {
        Button {
            HapticsManager.tap()
            scope = .ai
            runAICurate(prompt: query, autoPlay: false)
        } label: {
            HStack(spacing: 10) {
                Text(
                    AMRLocalization.format(
                        "search.ai_curate_banner",
                        en: "✨ Curate AI mix for “%@”",
                        ru: "✨ Собрать ИИ-подборку по запросу «%@»",
                        query
                    )
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(OLEDTheme.primaryText)
                .lineLimit(1)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption2.bold())
                    .foregroundStyle(OLEDTheme.cyanICE)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(OLEDTheme.crimsonLive.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(OLEDTheme.crimsonLive.opacity(0.32), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Reusable Cards & Grids

    private func heroSessionCard(
        badge: String,
        title: String,
        subtitle: String,
        tags: [String],
        primaryTitle: String,
        songs: [TrackInfo],
        playlistSaveName: String,
        queueName: String,
        curatorPrompt: String?,
        pinItem: AIPromptItem?
    ) -> some View {
        let isSaved = (savedPlaylistKey == playlistSaveName)

        return VStack(alignment: .leading, spacing: 10) {
            Text(badge)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(OLEDTheme.cyanICE)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(OLEDTheme.cyanICE.opacity(0.14), in: Capsule())

            Text(title)
                .font(.title3.weight(.bold))
                .foregroundStyle(OLEDTheme.primaryText)

            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.secondaryText)
            }

            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(tags, id: \.self) { tag in
                            Text(tag)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(OLEDTheme.secondaryText)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(OLEDTheme.surfaceElevated, in: Capsule())
                        }
                    }
                }
            }

            if !songs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        actionPill(icon: "play.fill", title: primaryTitle, tint: OLEDTheme.crimsonLive) {
                            HapticsManager.transportAction()
                            Task {
                                await session.playSearchResults(
                                    tracks: songs,
                                    startIndex: 0,
                                    shuffle: false,
                                    queueName: queueName,
                                    curatorPrompt: curatorPrompt
                                )
                            }
                        }

                        actionPill(
                            icon: "shuffle",
                            title: AMRLocalization.string("common.shuffle", en: "Shuffle", ru: "Перемешать"),
                            tint: OLEDTheme.primaryText
                        ) {
                            HapticsManager.transportAction()
                            Task {
                                await session.playSearchResults(
                                    tracks: songs,
                                    startIndex: nil,
                                    shuffle: true,
                                    queueName: queueName,
                                    curatorPrompt: curatorPrompt
                                )
                            }
                        }

                        if let pinItem, session.isDemoMode || (session.deviceAuth?.allowLibraryModification ?? true) {
                            let isPinned = isPromptPinned(pinItem.prompt)
                            actionPill(
                                icon: isPinned ? "star.fill" : "star",
                                title: isPinned
                                    ? AMRLocalization.string("ai.pinned_btn", en: "Pinned", ru: "В избранном")
                                    : AMRLocalization.string("ai.pin_btn", en: "Pin Vibe", ru: "Закрепить"),
                                tint: isPinned ? OLEDTheme.amberWarn : OLEDTheme.primaryText
                            ) {
                                HapticsManager.selection()
                                Task { await session.togglePinAIPrompt(pinItem) }
                            }
                        }

                        if session.deviceAuth?.allowLibraryModification ?? true {
                            actionPill(
                                icon: isSaved ? "checkmark" : "plus",
                                title: isSaved
                                    ? AMRLocalization.string("ai.saved_playlist", en: "Saved", ru: "Добавлено")
                                    : AMRLocalization.string("ai.save_playlist", en: "To Playlists", ru: "В плейлисты"),
                                tint: isSaved ? OLEDTheme.emerald : OLEDTheme.cyanICE
                            ) {
                                guard !isSaved else { return }
                                HapticsManager.tap()
                                savedPlaylistKey = playlistSaveName
                                Task { await session.savePlaylistToLibrary(name: playlistSaveName, tracks: songs) }
                            }
                        }

                        actionPill(
                            icon: "text.append",
                            title: AMRLocalization.string("queue.add_short", en: "To Queue", ru: "В очередь"),
                            tint: OLEDTheme.primaryText
                        ) {
                            HapticsManager.tap()
                            Task { await session.appendTracksToQueue(songs) }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private func songsListCard(
        _ songs: [TrackInfo],
        allQueueTracks: [TrackInfo]? = nil,
        queueName: String,
        searchQuery: String?,
        curatorPrompt: String?,
        showLibraryBadge: Bool = false,
        showStepNumbers: Bool = false
    ) -> some View {
        let playbackTracks = allQueueTracks ?? songs
        return VStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.offset) { idx, track in
                HStack(spacing: 10) {
                    if showStepNumbers {
                        Text(verbatim: String(format: "%02d", idx + 1))
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(OLEDTheme.cyanICE)
                            .frame(width: 24)
                    }

                    TrackRowView(
                        session: session,
                        track: track,
                        showLibraryBadge: showLibraryBadge,
                        onPlay: {
                            Task {
                                await session.playSearchResults(
                                    tracks: playbackTracks,
                                    startIndex: idx,
                                    shuffle: false,
                                    queueName: queueName,
                                    query: searchQuery,
                                    curatorPrompt: curatorPrompt
                                )
                            }
                        },
                        onActions: {
                            actionTrack = track
                        }
                    )
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                if idx < songs.count - 1 {
                    Divider()
                        .background(OLEDTheme.hairlineBorder)
                        .padding(.leading, showStepNumbers ? 98 : 66)
                }
            }
        }
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private func albumsGrid(_ albums: [AlbumInfo]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
            ForEach(albums, id: \.stableId) { album in
                Button {
                    HapticsManager.tap()
                    selectedAlbum = album
                } label: {
                    mediaGridCard(
                        artworkPath: album.artwork,
                        fallbackSymbol: "square.stack",
                        title: album.name,
                        subtitle: album.artist
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        Task { await session.playAlbum(album) }
                    } label: {
                        Label(AMRLocalization.string("album.play", en: "Play Album", ru: "Слушать альбом"), systemImage: "play.fill")
                    }
                    if (session.deviceAuth?.allowLibraryModification ?? true) && !session.isAlbumInLibrary(album) {
                        Button {
                            Task { await session.addAlbumToLibrary(album) }
                        } label: {
                            Label(AMRLocalization.string("album.add_lib", en: "Add to Library", ru: "В медиатеку"), systemImage: "plus")
                        }
                    }
                    if !album.artist.isEmpty {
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

    private func playlistsGrid(_ playlists: [PlaylistInfo]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
            ForEach(playlists, id: \.stableId) { playlist in
                let isInLib = (playlist.inLibrary == true) || (playlist.isLocal == true)
                    || session.playlists.contains { $0.name.caseInsensitiveCompare(playlist.name) == .orderedSame }
                let baseSub = playlist.curatorName ?? (
                    playlist.trackCount > 0
                        ? AMRLocalization.tracksCount(playlist.trackCount)
                        : "Apple Music"
                )
                let sub = isInLib
                    ? "✓ \(AMRLocalization.string("search.in_library", en: "In Library", ru: "В медиатеке")) • \(baseSub)"
                    : baseSub

                Button {
                    HapticsManager.tap()
                    selectedPlaylist = playlist
                } label: {
                    mediaGridCard(
                        artworkPath: playlist.artworkUrl,
                        fallbackSymbol: "music.note.list",
                        title: playlist.name,
                        subtitle: sub
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        Task { await session.playPlaylist(playlist) }
                    } label: {
                        Label(AMRLocalization.string("playlist.play", en: "Play Playlist", ru: "Слушать плейлист"), systemImage: "play.fill")
                    }
                    if (session.deviceAuth?.allowLibraryModification ?? true) && !isInLib {
                        Button {
                            Task { await session.addCatalogPlaylistToLibrary(playlist) }
                        } label: {
                            Label(AMRLocalization.string("playlist.add_lib", en: "Add to Playlists", ru: "В плейлисты"), systemImage: "plus")
                        }
                    }
                }
            }
        }
    }

    private func mediaGridCard(
        artworkPath: String?,
        fallbackSymbol: String,
        title: String,
        subtitle: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkImageView(
                artworkPath: artworkPath,
                transport: session.currentTransport,
                cornerRadius: 12,
                fallbackSymbol: fallbackSymbol
            )
            .aspectRatio(1, contentMode: .fit)

            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(OLEDTheme.primaryText)
                .lineLimit(1)

            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(OLEDTheme.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func artistsListCard(_ artists: [ArtistInfo]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(artists.enumerated()), id: \.element.stableId) { idx, artist in
                HStack(spacing: 12) {
                    Button {
                        HapticsManager.tap()
                        selectedArtist = artist
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkImageView(
                                artworkPath: artist.artwork,
                                transport: session.currentTransport,
                                cornerRadius: 21,
                                fallbackSymbol: "person.fill"
                            )
                            .frame(width: 42, height: 42)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(artist.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(OLEDTheme.primaryText)
                                    .lineLimit(1)

                                Text(artist.genre?.isEmpty == false ? (artist.genre ?? "") : AMRLocalization.string("search.artist_role", en: "Artist", ru: "Артист"))
                                    .font(.caption)
                                    .foregroundStyle(OLEDTheme.secondaryText)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticsManager.transportAction()
                        Task { await session.createRadioFromArtist(artist.name, id: artist.id) }
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(OLEDTheme.primaryText)
                            .frame(width: 30, height: 30)
                            .background(OLEDTheme.surfaceElevated, in: Circle())
                            .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AMRLocalization.string("artist.radio", en: "Artist Radio", ru: "Радио по артисту"))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)

                if idx < artists.count - 1 {
                    Divider()
                        .background(OLEDTheme.hairlineBorder)
                        .padding(.leading, 66)
                }
            }
        }
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(OLEDTheme.primaryText)
    }

    private func actionPill(
        icon: String,
        title: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(OLEDTheme.surfaceCard, in: Capsule())
            .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func emptyResultCard(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(OLEDTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 42)
    }

    private func errorRetryCard(_ message: String, onRetry: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(OLEDTheme.amberWarn)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(OLEDTheme.secondaryText)
                .multilineTextAlignment(.center)
            Button {
                HapticsManager.tap()
                onRetry()
            } label: {
                Label(
                    AMRLocalization.string("common.retry", en: "Retry", ru: "Повторить"),
                    systemImage: "arrow.clockwise"
                )
                .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(OLEDTheme.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    // MARK: - Search & AI Actions

    private func handleSearchTextChanged(_ newValue: String) {
        debounceTask?.cancel()
        let q = newValue.trimmingCharacters(in: .whitespacesAndNewlines)

        if scope == .bridge {
            return
        }

        if q.isEmpty {
            searchResults = nil
            accumulatedSongs = []
            errorMessage = nil
            if scope == .ai {
                aiResult = nil
            }
            isLoading = false
            return
        }

        if scope == .ai {
            if isIncompleteAIQuery(q) {
                return
            }
            debounceTask = Task {
                try? await Task.sleep(for: .milliseconds(560))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    runAICurate(prompt: q, autoPlay: false)
                }
            }
            return
        }

        debounceTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                runSearch(offset: 0)
            }
        }
    }

    private func handleSearchSubmit() {
        debounceTask?.cancel()
        let q = trimmedQuery
        guard !q.isEmpty else { return }

        if scope == .bridge {
            let parts = parseBridgeArrowQuery(q)
            if let parts {
                bridgeFromQuery = parts.from
                bridgeToQuery = parts.to
                runSonicBridge(autoPlay: false)
                return
            }
            scope = .all
        }

        if scope == .ai {
            runAICurate(prompt: q, autoPlay: false)
        } else {
            runSearch(offset: 0)
        }
    }

    private func onScopeChanged(to newScope: SearchScope) {
        debounceTask?.cancel()
        guard !trimmedQuery.isEmpty else {
            if newScope != .ai {
                aiResult = nil
            }
            return
        }
        if newScope == .bridge {
            if let parts = parseBridgeArrowQuery(trimmedQuery) {
                bridgeFromQuery = parts.from
                bridgeToQuery = parts.to
            }
            return
        }
        if newScope == .ai {
            runAICurate(prompt: trimmedQuery, autoPlay: false)
        } else {
            runSearch(offset: 0)
        }
    }

    private func runSearch(offset: Int) {
        let query = trimmedQuery
        guard !query.isEmpty else { return }

        requestCounter += 1
        let reqId = requestCounter
        errorMessage = nil
        if offset == 0 {
            isLoading = true
        } else {
            isLoadingMore = true
        }

        let currentScopeParam = scope.rawValue
        Task {
            defer {
                if reqId == requestCounter {
                    isLoading = false
                    isLoadingMore = false
                }
            }
            do {
                let response = try await session.search(
                    query: query,
                    scope: currentScopeParam,
                    offset: offset,
                    limit: 25,
                    requestId: reqId
                )
                guard reqId == requestCounter else { return }
                if offset > 0 {
                    accumulatedSongs.append(contentsOf: response.songs)
                    searchResults = response
                } else {
                    accumulatedSongs = response.songs
                    searchResults = response
                }
            } catch {
                guard reqId == requestCounter else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func runAICurate(prompt: String, autoPlay: Bool) {
        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        requestCounter += 1
        let reqId = requestCounter
        isLoading = true
        errorMessage = nil
        savedPlaylistKey = nil
        Task {
            defer {
                if reqId == requestCounter {
                    isLoading = false
                }
            }
            do {
                let res = try await session.curateAI(prompt: clean, autoPlay: autoPlay, requestId: reqId)
                guard reqId == requestCounter else { return }
                aiResult = res
            } catch {
                guard reqId == requestCounter else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func runSonicBridge(autoPlay: Bool) {
        let fromQ = bridgeFromQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let toQ = bridgeToQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fromQ.isEmpty && !toQ.isEmpty else { return }

        requestCounter += 1
        let reqId = requestCounter
        isLoading = true
        errorMessage = nil
        savedPlaylistKey = nil
        Task {
            defer {
                if reqId == requestCounter {
                    isLoading = false
                }
            }
            do {
                let res = try await session.buildSonicBridge(
                    from: fromQ,
                    to: toQ,
                    steps: bridgeSteps,
                    autoPlay: autoPlay,
                    requestId: reqId
                )
                guard reqId == requestCounter else { return }
                bridgeResult = res
            } catch {
                guard reqId == requestCounter else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Helpers

    private func isPromptPinned(_ prompt: String) -> Bool {
        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return session.aiCuratorSettings?.pinned.contains {
            $0.prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == clean
        } ?? false
    }

    private func rotatedPromptBatch() -> [AIPromptItem] {
        let serverItems = session.aiCuratorSettings?.suggestions ?? []
        var merged = serverItems
        for preset in Self.fallbackPromptPool {
            if !merged.contains(where: { $0.prompt.caseInsensitiveCompare(preset.prompt) == .orderedSame }) {
                merged.append(preset)
            }
        }
        guard !merged.isEmpty else { return [] }
        let batchSize = min(5, merged.count)
        let offset = (promptRotationSeed * batchSize) % merged.count
        var slice: [AIPromptItem] = []
        for idx in 0..<batchSize {
            slice.append(merged[(offset + idx) % merged.count])
        }
        return slice
    }

    private func parseBridgeArrowQuery(_ query: String) -> (from: String, to: String)? {
        for sep in ["->", "→", "—>"] {
            let parts = query.components(separatedBy: sep).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty {
                return (parts[0], parts.dropFirst().joined(separator: " "))
            }
        }
        return nil
    }

    private func isIncompleteAIQuery(_ clean: String) -> Bool {
        if clean.count < 3 { return true }
        let lower = clean.lowercased()
        return ["в стиле", "похож", "как у", "in the style", "similar to"].contains(where: { lower == $0 })
    }

    private static let bridgeExamples: [(title: String, from: String, to: String)] = [
        ("🎷 Miles Davis → ⚡ Daft Punk", "Miles Davis — Blue in Green", "Daft Punk — Veridis Quo"),
        ("🎸 Pink Floyd → 🎹 Nils Frahm", "Pink Floyd — Shine On You Crazy Diamond", "Nils Frahm — Says"),
        ("🎻 Hans Zimmer → 🌌 Massive Attack", "Hans Zimmer — Time", "Massive Attack — Teardrop"),
        ("🌙 Sade → 🎛 Radiohead", "Sade — No Ordinary Love", "Radiohead — Everything In Its Right Place")
    ]

    private static let fallbackPromptPool: [AIPromptItem] = [
        AIPromptItem(
            label: "🎷 Midnight noir jazz with warm sax",
            prompt: "Late-night noir jazz with warm tenor sax and upright bass",
            labelRU: "🎷 Ночной нуар-джаз с саксофоном",
            promptRU: "Ночной нуар-джаз с тёплым саксофоном и контрабасом",
            labelEN: "🎷 Midnight noir jazz with warm sax",
            promptEN: "Late-night noir jazz with warm tenor sax and upright bass"
        ),
        AIPromptItem(
            label: "🎸 70s analog prog rock",
            prompt: "1970s analog progressive rock with wide holographic soundstage",
            labelRU: "🎸 Аналоговый прог-рок 70-х",
            promptRU: "Аналоговый прог-рок 70-х с широкой голографической сценой",
            labelEN: "🎸 70s analog prog rock",
            promptEN: "1970s analog progressive rock with wide holographic soundstage"
        ),
        AIPromptItem(
            label: "🎹 Ambient & felt piano focus",
            prompt: "Deep ambient and neoclassical felt piano for focus",
            labelRU: "🎹 Эмбиент и пианино для фокуса",
            promptRU: "Глубокий эмбиент и неоклассическое пианино для фокуса",
            labelEN: "🎹 Ambient & felt piano focus",
            promptEN: "Deep ambient and neoclassical felt piano for focus"
        ),
        AIPromptItem(
            label: "🎙️ Reference vocals & acoustics",
            prompt: "Audiophile reference female vocals and intimate acoustic instruments",
            labelRU: "🎙️ Эталонный вокал и акустика",
            promptRU: "Аудиофильский эталонный женский вокал и живая акустика",
            labelEN: "🎙️ Reference vocals & acoustics",
            promptEN: "Audiophile reference female vocals and intimate acoustic instruments"
        ),
        AIPromptItem(
            label: "🌃 80s analog synthwave",
            prompt: "Cinematic 1980s synthwave with deep analog synthesizers",
            labelRU: "🌃 Кинематографичный синтвейв 80-х",
            promptRU: "Кинематографичный синтвейв 80-х и глубокий аналоговый синт",
            labelEN: "🌃 80s analog synthwave",
            promptEN: "Cinematic 1980s synthwave with deep analog synthesizers"
        )
    ]
}

private struct SearchNavigationChromeModifier: ViewModifier {
    let isDesktopSplit: Bool
    @Binding var searchText: String
    let prompt: String
    let onSubmit: () -> Void

    func body(content: Content) -> some View {
        if isDesktopSplit {
            content
                .toolbar(.hidden, for: .navigationBar)
        } else {
            content
                .navigationTitle(AMRLocalization.string("tab.search", en: "Search", ru: "Поиск"))
                .navigationBarTitleDisplayMode(.large)
                .searchable(
                    text: $searchText,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: prompt
                )
                .onSubmit(of: .search, onSubmit)
        }
    }
}
