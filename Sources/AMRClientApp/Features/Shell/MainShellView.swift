import AMRKit
import SwiftUI
import UIKit

/// Responsive connected shell supporting:
/// 1. iPhone Portrait: Apple Music-style 5-section bottom dock (`Главная`, `Плейлисты`, `Медиатека`, `Очередь`, `Поиск`), floating Mini-Player bar above the sections, and expandable full-screen Now Playing sheet
/// 2. iPhone Landscape: Automatic Compact StandBy ("урезанный ТВ режим") w/ Wake Lock
/// 3. iPad Landscape: Left Player Deck + Right Library / Queue / Booklet / Home / AI Workspace
/// 4. Fullscreen StandBy / TV Mode modal from any orientation
public struct MainShellView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Bindable var session: AMRSessionStore

    @State private var selectedTab: ShellTab
    @State private var showNowPlayingSheet: Bool
    @State private var showSignalPathSheet: Bool
    @State private var showTVMode: Bool
    @State private var shortcutBooklet: BookletInfo?
    @State private var searchText: String = ""
    @State private var bridgeFromQuery: String = ""
    @State private var bridgeTriggerToken: Int = 0
    @State private var genreSearchTriggerToken: Int = 0
    @State private var pushedAlbumFromPlayer: AlbumInfo?
    @State private var bottomDockHeight: CGFloat = 122
    @State private var loadedTabs: Set<ShellTab>
    @State private var didResolveInitialTab: Bool = false
    @State private var isIPadLandscapeLayout: Bool = false
    @State private var isKeyboardVisible: Bool = false
    @Namespace private var nowPlayingZoomNamespace

    #if DEBUG
    private var debugInitialSearchQuery: String? {
        for arg in ProcessInfo.processInfo.arguments {
            if arg.hasPrefix("--search-query=") {
                return String(arg.dropFirst("--search-query=".count))
            }
        }
        return nil
    }
    #else
    private var debugInitialSearchQuery: String? { nil }
    #endif

    private static var hasDebugTabOverride: Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--tab-player") || args.contains("--tab-now-playing")
            || args.contains("--tab-home") || args.contains("--tab-playlists")
            || args.contains("--tab-library") || args.contains("--tab-queue")
            || args.contains("--tab-search")
        #else
        return false
        #endif
    }

    public init(session: AMRSessionStore) {
        self.session = session
        let initialTab: ShellTab = {
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--tab-home") { return .home }
            if args.contains("--tab-playlists") { return .playlists }
            if args.contains("--tab-library") { return .library }
            if args.contains("--tab-queue") { return .queue }
            if args.contains("--tab-search") { return .search }
            #endif
            return .home
        }()
        let shouldPresentPlayerInitially: Bool = {
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--tab-player") || args.contains("--tab-now-playing") { return true }
            if Self.hasDebugTabOverride { return false }
            #endif
            return UIDevice.current.userInterfaceIdiom != .pad && session.playerStatus.isPlaying
        }()
        _selectedTab = State(initialValue: initialTab)
        _showNowPlayingSheet = State(initialValue: shouldPresentPlayerInitially)
        _loadedTabs = State(initialValue: [initialTab])
        #if DEBUG
        _showSignalPathSheet = State(initialValue: ProcessInfo.processInfo.arguments.contains("--open-signal"))
        _showTVMode = State(initialValue: ProcessInfo.processInfo.arguments.contains("--open-tv"))
        #else
        _showSignalPathSheet = State(initialValue: false)
        _showTVMode = State(initialValue: false)
        #endif
    }

    fileprivate enum ShellTab: String, Hashable, CaseIterable {
        case home
        case playlists
        case library
        case queue
        case search

        var title: String {
            switch self {
            case .home: return AMRLocalization.string("tab.home", en: "Home", ru: "Главная")
            case .playlists: return AMRLocalization.string("tab.playlists", en: "Playlists", ru: "Плейлисты")
            case .library: return AMRLocalization.string("tab.library", en: "Library", ru: "Медиатека")
            case .queue: return AMRLocalization.string("tab.queue", en: "Queue", ru: "Очередь")
            case .search: return AMRLocalization.string("tab.search", en: "Search", ru: "Поиск")
            }
        }
    }

    private var isIPadDevice: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    public var body: some View {
        shellWithLifecycle
            .onChange(of: session.playerPresentationRequestToken) { _, _ in
                guard !Self.hasDebugTabOverride else { return }
                let hadBlockingSheet = (pushedAlbumFromPlayer != nil) || showSignalPathSheet
                pushedAlbumFromPlayer = nil
                showSignalPathSheet = false
                if !isIPadLandscapeLayout && !showNowPlayingSheet {
                    if hadBlockingSheet {
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(350))
                            showNowPlayingSheet = true
                        }
                    } else {
                        showNowPlayingSheet = true
                    }
                }
            }
            .onChange(of: session.pendingDeepLinkTarget) { _, _ in
                consumePendingDeepLinkIfNeeded()
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("AMRDeepLinkOpenNotification"))) { note in
                guard let target = note.object as? String else { return }
                session.pendingDeepLinkTarget = nil
                applyDeepLinkTarget(target)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                withAnimation(.easeOut(duration: 0.18)) {
                    isKeyboardVisible = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                withAnimation(.easeOut(duration: 0.18)) {
                    isKeyboardVisible = false
                }
            }
    }

    private var shellWithLifecycle: some View {
        shellWithModals
            .task(id: session.playerStatus.track?.resolvedArtworkPath ?? "") {
                let path = session.playerStatus.track?.resolvedArtworkPath ?? ""
                guard let bundledName = ArtworkCacheManager.bundledAssetName(for: path),
                      let cgImage = UIImage(named: bundledName)?.cgImage else {
                    return
                }
                await session.extractLocalVisionPaletteIfNeeded(from: cgImage, artworkPath: path)
            }
            .overlay(alignment: .top) {
                topBannerToastOverlay
            }
            .animation(.easeInOut(duration: 0.22), value: session.toastMessage ?? session.bannerError)
            .onAppear {
                consumePendingDeepLinkIfNeeded()
                if session.hasReceivedInitialPlayerStatus && !didResolveInitialTab {
                    didResolveInitialTab = true
                    applyPlaybackLandingTab()
                }
            }
            .onChange(of: session.hasReceivedInitialPlayerStatus) { _, ready in
                guard ready, !didResolveInitialTab else { return }
                didResolveInitialTab = true
                guard !session.hasUserInitiatedPlaybackInCurrentSession else { return }
                applyPlaybackLandingTab()
            }
            .onChange(of: session.activeHostProfile?.id) { _, _ in
                didResolveInitialTab = false
            }
    }

    private var shellWithModals: some View {
        GeometryReader { geo in
            let isIPadLandscape = isIPadDevice
                && horizontalSizeClass == .regular
                && geo.size.width > geo.size.height
            let isRawCompactLandscape = !isIPadDevice
                && (verticalSizeClass == .compact || (geo.size.width > geo.size.height && geo.size.height <= 540))
            let isCompactStandbyActive = isRawCompactLandscape
                && !showNowPlayingSheet
                && !showSignalPathSheet
                && pushedAlbumFromPlayer == nil
                && !isKeyboardVisible

            Group {
                if isIPadLandscape {
                    IPadSplitShellView(
                        session: session,
                        totalWidth: geo.size.width,
                        isTVModePresented: showTVMode || showSignalPathSheet,
                        selectedTab: $selectedTab,
                        searchText: $searchText,
                        bridgeFromQuery: $bridgeFromQuery,
                        bridgeTriggerToken: $bridgeTriggerToken,
                        genreSearchTriggerToken: $genreSearchTriggerToken,
                        onOpenTVMode: { showTVMode = true }
                    )
                } else {
                    ZStack {
                        portraitTabShell(isCoveredByOverlay: isCompactStandbyActive)
                            .opacity(isCompactStandbyActive ? 0 : 1)
                            .allowsHitTesting(!isCompactStandbyActive)
                            .accessibilityHidden(isCompactStandbyActive)

                        if isCompactStandbyActive {
                            TVModeView(
                                session: session,
                                isCompactMobileLandscape: true,
                                onClose: nil,
                                onExpandToFullTV: nil
                            )
                            .transition(.opacity)
                            .zIndex(5)
                        }
                    }
                }
            }
            .onAppear {
                isIPadLandscapeLayout = isIPadLandscape
            }
            .onChange(of: isIPadLandscape) { _, nowSplit in
                isIPadLandscapeLayout = nowSplit
                if nowSplit && showNowPlayingSheet {
                    showNowPlayingSheet = false
                }
            }
        }
        .background {
            hardwareKeyboardShortcutsHost
        }
        .sheet(isPresented: $showNowPlayingSheet) {
            NowPlayingSheetView(
                session: session,
                onOpenTVMode: isIPadDevice ? { showTVMode = true } : nil,
                onNavigateToAlbum: nil,
                onLaunchSonicBridge: { seed in
                    bridgeFromQuery = seed
                    bridgeTriggerToken += 1
                    selectedTab = .search
                }
            )
            .navigationTransition(.zoom(sourceID: "nowPlayingMiniHero", in: nowPlayingZoomNamespace))
        }
        .fullScreenCover(isPresented: $showTVMode) {
            TVModeView(
                session: session,
                isCompactMobileLandscape: false,
                onClose: { showTVMode = false }
            )
        }
        .sheet(isPresented: $showSignalPathSheet) {
            SignalPathSheetView(session: session)
                .pwaSignalPathSheetPresentation()
        }
        .sheet(item: $shortcutBooklet) { booklet in
            BookletSheetView(booklet: booklet, session: session)
        }
        .sheet(item: $pushedAlbumFromPlayer) { album in
            NavigationStack {
                AlbumDetailView(
                    session: session,
                    album: album,
                    onLaunchSonicBridge: { seed in
                        pushedAlbumFromPlayer = nil
                        bridgeFromQuery = seed
                        bridgeTriggerToken += 1
                        selectedTab = .search
                    }
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")) {
                            pushedAlbumFromPlayer = nil
                        }
                    }
                }
            }
            .amrModalToastOverlay(session: session)
        }
    }

    @ViewBuilder
    private var topBannerToastOverlay: some View {
        if let message = session.toastMessage ?? session.bannerError {
            let isError = session.bannerError != nil && session.toastMessage == nil
            HStack(spacing: 8) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isError ? OLEDTheme.amberWarn : OLEDTheme.emerald)
                Text(message)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(OLEDTheme.surfaceElevated.opacity(0.95), in: Capsule())
            .overlay(Capsule().stroke(OLEDTheme.borderBright, lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 12, y: 4)
            .padding(.top, 8)
            .padding(.horizontal, 16)
            .transition(.move(edge: .top).combined(with: .opacity))
            .task(id: message) {
                try? await Task.sleep(for: .seconds(2.6))
                guard !Task.isCancelled else { return }
                if session.toastMessage == message { session.toastMessage = nil }
                if session.bannerError == message { session.bannerError = nil }
            }
        }
    }

    private func applyPlaybackLandingTab() {
        guard !Self.hasDebugTabOverride else { return }
        if session.playerStatus.isPlaying {
            if !isIPadLandscapeLayout && !showNowPlayingSheet {
                showNowPlayingSheet = true
            }
        } else {
            if showNowPlayingSheet {
                showNowPlayingSheet = false
            }
            if selectedTab != .home {
                withAnimation(.snappy(duration: 0.22)) {
                    selectedTab = .home
                }
            }
        }
    }

    private func consumePendingDeepLinkIfNeeded() {
        guard let target = session.pendingDeepLinkTarget else { return }
        session.pendingDeepLinkTarget = nil
        applyDeepLinkTarget(target)
    }

    private func applyDeepLinkTarget(_ target: String) {
        switch target {
        case "standby", "tv":
            let hadSheet = showNowPlayingSheet || showSignalPathSheet
            showNowPlayingSheet = false
            showSignalPathSheet = false
            if hadSheet {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    showTVMode = true
                }
            } else {
                showTVMode = true
            }
        case "signal", "dsp":
            let hadSheet = showNowPlayingSheet || showTVMode
            showNowPlayingSheet = false
            showTVMode = false
            if hadSheet {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    showSignalPathSheet = true
                }
            } else {
                showSignalPathSheet = true
            }
        case "player", "nowplaying":
            if !isIPadLandscapeLayout {
                let hadSheet = showSignalPathSheet || showTVMode
                showSignalPathSheet = false
                showTVMode = false
                if hadSheet {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        showNowPlayingSheet = true
                    }
                } else {
                    showNowPlayingSheet = true
                }
            }
        default:
            break
        }
    }

    private func portraitTabShell(isCoveredByOverlay: Bool) -> some View {
        let motionCovered = isCoveredByOverlay
            || showNowPlayingSheet
            || showTVMode
            || showSignalPathSheet
            || pushedAlbumFromPlayer != nil

        return ZStack {
            tabLayer(for: .home, isMotionCovered: motionCovered) {
                NavigationStack {
                    HomeFeedContentView(
                        session: session,
                        showEmbeddedPlayerCard: false,
                        showBrandHeaderLogo: true,
                        onOpenNowPlaying: { showNowPlayingSheet = true },
                        onLaunchSonicBridge: { seed in
                            bridgeFromQuery = seed
                            bridgeTriggerToken += 1
                            selectedTab = .search
                        },
                        onSelectGenreQuery: { query in
                            searchText = query
                            genreSearchTriggerToken += 1
                            selectedTab = .search
                        }
                    )
                }
            }

            tabLayer(for: .playlists, isMotionCovered: motionCovered) {
                NavigationStack {
                    PlaylistsContentView(session: session) { seed in
                        bridgeFromQuery = seed
                        bridgeTriggerToken += 1
                        selectedTab = .search
                    }
                }
            }

            tabLayer(for: .library, isMotionCovered: motionCovered) {
                NavigationStack {
                    LibraryContentView(session: session) { seed in
                        bridgeFromQuery = seed
                        bridgeTriggerToken += 1
                        selectedTab = .search
                    }
                }
            }

            tabLayer(for: .queue, isMotionCovered: motionCovered) {
                NavigationStack {
                    QueueContentView(session: session) { seed in
                        bridgeFromQuery = seed
                        bridgeTriggerToken += 1
                        selectedTab = .search
                    }
                }
            }

            tabLayer(for: .search, isMotionCovered: motionCovered) {
                NavigationStack {
                    SearchAndAIContentView(
                        session: session,
                        searchText: $searchText,
                        bridgeFromQuery: $bridgeFromQuery,
                        bridgeTriggerToken: bridgeTriggerToken,
                        genreTriggerToken: genreSearchTriggerToken,
                        initialQuery: debugInitialSearchQuery
                    )
                }
            }
        }
        .environment(\.amrBottomDockInset, bottomDockHeight)
        .onAppear {
            loadedTabs.insert(selectedTab)
        }
        .onChange(of: selectedTab) { _, newTab in
            loadedTabs.insert(newTab)
        }
        .overlay(alignment: .bottom) {
            AMRBottomChromeOverlay(
                session: session,
                items: pwaTabDescriptors,
                selectedTab: $selectedTab,
                isPlayerSheetOpen: showNowPlayingSheet,
                isKeyboardVisible: isKeyboardVisible,
                zoomNamespace: nowPlayingZoomNamespace,
                onOpenPlayer: {
                    HapticsManager.tap()
                    showNowPlayingSheet = true
                }
            )
            .frame(maxWidth: isIPadDevice ? 560 : .infinity)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                if newHeight > 20, abs(bottomDockHeight - newHeight) > 0.5 {
                    bottomDockHeight = newHeight
                }
            }
        }
#if DEBUG
        .task {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--tab-player") || args.contains("--tab-now-playing") {
                showNowPlayingSheet = true
            } else if args.contains("--tab-home") {
                selectedTab = .home
            } else if args.contains("--tab-playlists") {
                selectedTab = .playlists
            } else if args.contains("--tab-library") {
                selectedTab = .library
            } else if args.contains("--tab-queue") {
                selectedTab = .queue
            } else if args.contains("--tab-search") {
                selectedTab = .search
            }
        }
#endif
    }

    private var pwaTabDescriptors: [PWATabDescriptor<ShellTab>] {
        [
            PWATabDescriptor(
                tab: .home,
                title: AMRLocalization.string("tab.home", en: "Home", ru: "Главная"),
                systemImage: "house.fill"
            ),
            PWATabDescriptor(
                tab: .playlists,
                title: AMRLocalization.string("tab.playlists", en: "Playlists", ru: "Плейлисты"),
                systemImage: "music.note.list"
            ),
            PWATabDescriptor(
                tab: .library,
                title: AMRLocalization.string("tab.library", en: "Library", ru: "Медиатека"),
                systemImage: "square.stack.fill"
            ),
            PWATabDescriptor(
                tab: .queue,
                title: AMRLocalization.string("tab.queue", en: "Queue", ru: "Очередь"),
                systemImage: "list.bullet"
            ),
            PWATabDescriptor(
                tab: .search,
                title: AMRLocalization.string("tab.search", en: "Search", ru: "Поиск"),
                systemImage: "magnifyingglass"
            )
        ]
    }

    @ViewBuilder
    private func tabLayer<Content: View>(
        for tab: ShellTab,
        isMotionCovered: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isActive = selectedTab == tab
        if isActive || loadedTabs.contains(tab) {
            content()
                .environment(\.amrIsTabVisible, isActive && !isMotionCovered)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(isActive ? 1 : 0)
                .allowsHitTesting(isActive)
                .zIndex(isActive ? 1 : 0)
                .accessibilityHidden(!isActive)
        }
    }
    // MARK: - iPad / Hardware Keyboard Shortcuts (`Magic Keyboard`)

    @ViewBuilder
    private var hardwareKeyboardShortcutsHost: some View {
        let canCaptureSpace = !isKeyboardVisible
            && selectedTab != .search
            && !showSignalPathSheet
            && pushedAlbumFromPlayer == nil
            && shortcutBooklet == nil

        ZStack {
            if canCaptureSpace {
                Button("") {
                    Task { await session.togglePlayPause() }
                }
                .keyboardShortcut(.space, modifiers: [])
            }

            Button("") {
                Task { await session.nextTrack() }
            }
            .keyboardShortcut(.rightArrow, modifiers: [.command])

            Button("") {
                Task { await session.previousTrack() }
            }
            .keyboardShortcut(.leftArrow, modifiers: [.command])

            Button("") {
                Task { await session.stepVolume(by: 2) }
            }
            .keyboardShortcut(.upArrow, modifiers: [.command])

            Button("") {
                Task { await session.stepVolume(by: -2) }
            }
            .keyboardShortcut(.downArrow, modifiers: [.command])

            Button("") {
                showNowPlayingSheet = false
                showTVMode = false
                selectedTab = .search
            }
            .keyboardShortcut("f", modifiers: [.command])

            Button("") {
                showTVMode.toggle()
            }
            .keyboardShortcut("t", modifiers: [.command])

            Button("") {
                showSignalPathSheet.toggle()
            }
            .keyboardShortcut("s", modifiers: [.command])

            Button("") {
                if let booklet = session.currentTrackBooklet, booklet.isAvailable {
                    shortcutBooklet = booklet
                } else if let track = session.playerStatus.track, !track.album.isEmpty {
                    Task {
                        if let fetched = try? await session.fetchBooklet(
                            albumId: track.extractedCatalogAlbumId,
                            album: track.album,
                            artist: track.artist
                        ), fetched.isAvailable {
                            shortcutBooklet = fetched
                        }
                    }
                }
            }
            .keyboardShortcut("b", modifiers: [.command])

            Button("") {
                Task { await session.toggleLateNightDRCQuick() }
            }
            .keyboardShortcut("l", modifiers: [.command])

            Button("") {
                Task { await session.toggleVoiceDucking() }
            }
            .keyboardShortcut("d", modifiers: [.command])

            if showTVMode || showSignalPathSheet || shortcutBooklet != nil || showNowPlayingSheet {
                Button("") {
                    showTVMode = false
                    showSignalPathSheet = false
                    shortcutBooklet = nil
                    showNowPlayingSheet = false
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PWATabDescriptor<TabID: Hashable> {
    let tab: TabID
    let title: String
    let systemImage: String
}

/// Combined Apple Music iPhone bottom stack: floating Mini-Player bar directly above the 5-section Tab Bar.
private struct AMRBottomChromeOverlay<TabID: Hashable>: View {
    let session: AMRSessionStore
    let items: [PWATabDescriptor<TabID>]
    @Binding var selectedTab: TabID
    let isPlayerSheetOpen: Bool
    let isKeyboardVisible: Bool
    let zoomNamespace: Namespace.ID
    let onOpenPlayer: () -> Void

    var body: some View {
        VStack(spacing: 7) {
            AMRAppleMusicMiniPlayerBar(
                session: session,
                isPlayerSheetOpen: isPlayerSheetOpen,
                onOpenPlayer: onOpenPlayer
            )
            .matchedTransitionSource(id: "nowPlayingMiniHero", in: zoomNamespace)

            PWABottomTabBar(
                items: items,
                selectedTab: $selectedTab
            )
        }
        .padding(.top, 4)
        .opacity(isKeyboardVisible ? 0 : 1)
        .allowsHitTesting(!isKeyboardVisible)
        .accessibilityHidden(isKeyboardVisible)
    }
}

/// Apple Music-inspired floating Mini-Player pill perched right above the bottom sections dock.
private struct AMRAppleMusicMiniPlayerBar: View {
    let session: AMRSessionStore
    let isPlayerSheetOpen: Bool
    let onOpenPlayer: () -> Void

    private var isStreamLoading: Bool {
        session.playerStatus.isAmpWarmingUp
            || session.playerStatus.isStreamStalled == true
            || session.playerStatus.isBuffering == true
            || session.playerStatus.isStagingBuffer == true
    }

    var body: some View {
        let track = session.playerStatus.track
        let hasTrack = (track?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        let titleText = hasTrack
            ? (track?.name ?? "")
            : AMRLocalization.string("player.not_playing", en: "Not Playing", ru: "Не исполняется")
        let subtitleText: String = {
            if session.playerStatus.isAmpWarmingUp {
                let cleanBrand = (session.playerStatus.ampBrandName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let rem = max(0, session.playerStatus.ampWarmupRemainingSec ?? session.playerStatus.ampPowerOnDelaySec ?? 5)
                if !cleanBrand.isEmpty {
                    if rem > 0 {
                        return AMRLocalization.format("amp.warmup_countdown", en: "⚡ Powering on %@ (%ds)…", ru: "⚡ Включение %@ (%d с)…", cleanBrand, rem)
                    }
                    return AMRLocalization.format("amp.warmup_plain", en: "⚡ Powering on %@…", ru: "⚡ Включение %@…", cleanBrand)
                } else {
                    if rem > 0 {
                        return AMRLocalization.format("amp.warmup_generic_countdown", en: "⚡ Powering on amplifier (%ds)…", ru: "⚡ Включение усилителя (%d с)…", rem)
                    }
                    return AMRLocalization.string("amp.warmup_generic_plain", en: "⚡ Powering on amplifier…", ru: "⚡ Включение усилителя…")
                }
            }
            if hasTrack {
                let artist = track?.artist.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if isStreamLoading {
                    let loadingLabel = AMRLocalization.string("player.loading_stream", en: "Loading…", ru: "Загрузка…")
                    if artist.isEmpty {
                        return loadingLabel
                    }
                    return artist.contains("…") ? artist : "\(artist) · \(loadingLabel)"
                }
                let quality = session.playerStatus.shortQualityPill
                return [artist, quality].filter { !$0.isEmpty }.joined(separator: " · ")
            }
            return session.activeHostProfile?.displayName ?? "AMR"
        }()
        let miniPlaque = AMRAnimatedPlaqueSpec.match(
            title: track?.name ?? "",
            subtitle: track?.artist ?? "",
            id: track?.id ?? "",
            url: track?.url ?? "",
            artwork: track?.resolvedArtworkPath ?? "",
            itemType: session.playerStatus.isRadio ? "station" : "track"
        )

        HStack(spacing: 10) {
            Button(action: onOpenPlayer) {
                HStack(spacing: 11) {
                    PlaqueOrArtworkView(
                        spec: miniPlaque,
                        artworkPath: track?.resolvedArtworkPath,
                        trackSignature: track?.canonicalTrackSignature,
                        transport: session.currentTransport,
                        cornerRadius: 9,
                        fallbackSymbol: session.playerStatus.isRadio ? "dot.radiowaves.left.and.right" : "music.note"
                    )
                    .frame(width: 40, height: 40)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 5, y: 2)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(titleText)
                            .font(.system(size: 14.5, weight: hasTrack ? .semibold : .medium))
                            .foregroundStyle(hasTrack ? OLEDTheme.primaryText : OLEDTheme.secondaryText)
                            .lineLimit(1)

                        Text(subtitleText)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(hasTrack ? OLEDTheme.secondaryText : OLEDTheme.tertiaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                AMRLocalization.string("miniplayer.open", en: "Open Player", ru: "Открыть плеер")
            )

            HStack(spacing: 2) {
                Button {
                    HapticsManager.transportAction()
                    if hasTrack {
                        Task { await session.togglePlayPause() }
                    } else {
                        onOpenPlayer()
                    }
                } label: {
                    ZStack {
                        if isStreamLoading {
                            ProgressView()
                                .scaleEffect(0.78)
                                .tint(.white)
                        } else {
                            Image(systemName: session.playerStatus.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(hasTrack ? OLEDTheme.primaryText : OLEDTheme.secondaryText.opacity(0.55))
                        }
                    }
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    session.playerStatus.isPlaying
                        ? AMRLocalization.string("player.pause", en: "Pause", ru: "Пауза")
                        : AMRLocalization.string("player.play", en: "Play", ru: "Воспроизвести")
                )

                Button {
                    guard hasTrack else { return }
                    HapticsManager.transportAction()
                    Task { await session.nextTrack() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(hasTrack ? OLEDTheme.primaryText : OLEDTheme.secondaryText.opacity(0.4))
                        .frame(width: 36, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!hasTrack)
                .accessibilityLabel(AMRLocalization.string("player.next", en: "Next Track", ru: "Следующий трек"))
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 8)
        .frame(height: 56)
        .glassEffect(
            .regular.tint(Color.black.opacity(0.42)).interactive(),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(alignment: .bottom) {
            if hasTrack && session.scrubberClock.duration > 1 {
                MiniPlayerProgressHairline(
                    session: session,
                    isPaused: !session.playerStatus.isPlaying || isPlayerSheetOpen
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 3)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.42), radius: 14, y: 6)
        .padding(.horizontal, 8)
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    if dy < -24 && abs(dy) > abs(dx) {
                        onOpenPlayer()
                    } else if hasTrack && abs(dx) > 46 && abs(dx) > abs(dy) * 1.35 {
                        HapticsManager.transportAction()
                        if dx < 0 {
                            Task { await session.nextTrack() }
                        } else {
                            Task { await session.previousTrack() }
                        }
                    }
                }
        )
    }
}

private struct MiniPlayerProgressHairline: View {
    let session: AMRSessionStore
    let isPaused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.4, paused: isPaused)) { context in
            let duration = max(1.0, session.scrubberClock.duration)
            let pos = min(max(0.0, session.scrubberClock.position(at: context.date)), duration)
            let ratio = CGFloat(pos / duration)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                        .frame(height: 2)
                    Capsule()
                        .fill(Color.white.opacity(0.78))
                        .frame(width: max(2, geo.size.width * ratio), height: 2)
                }
            }
            .frame(height: 2)
            .allowsHitTesting(false)
        }
    }
}

/// Custom 5-section bottom dock (`Главная`, `Плейлисты`, `Медиатека`, `Очередь`, `Поиск`).
private struct PWABottomTabBar<TabID: Hashable>: View {
    let items: [PWATabDescriptor<TabID>]
    @Binding var selectedTab: TabID
    @Namespace private var selectionNamespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.tab) { item in
                tabButton(for: item)
            }
        }
        .padding(4)
        .glassEffect(.regular.tint(Color.black.opacity(0.38)).interactive(), in: Capsule())
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .padding(.horizontal, 8)
        .padding(.bottom, 2)
    }

    private func tabButton(for item: PWATabDescriptor<TabID>) -> some View {
        let isSelected = selectedTab == item.tab
        return Button {
            guard selectedTab != item.tab else { return }
            HapticsManager.selection()
            withAnimation(.snappy(duration: 0.22)) {
                selectedTab = item.tab
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 17, weight: isSelected ? .semibold : .medium))
                    .symbolRenderingMode(.monochrome)
                    .frame(height: 20)

                Text(item.title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .allowsTightening(true)
            }
            .foregroundStyle(isSelected ? OLEDTheme.primaryText : OLEDTheme.primaryText.opacity(0.58))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .background {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.16))
                        .matchedGeometryEffect(id: "pwaTabPill", in: selectionNamespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - iPad Landscape Split-View Workspace

private struct IPadSplitShellView: View {
    @Bindable var session: AMRSessionStore
    let totalWidth: CGFloat
    let isTVModePresented: Bool
    @Binding var selectedTab: MainShellView.ShellTab
    @Binding var searchText: String
    @Binding var bridgeFromQuery: String
    @Binding var bridgeTriggerToken: Int
    @Binding var genreSearchTriggerToken: Int
    let onOpenTVMode: () -> Void

    @State private var splitNavPath: AlbumInfo?
    @State private var inlineBooklet: BookletInfo?
    @State private var inlineBookletFollowsCurrentTrack = false

    private func showInlineBooklet(_ booklet: BookletInfo) {
        let currentAlbum = (session.playerStatus.track?.album ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let bookletAlbum = (booklet.albumName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        inlineBookletFollowsCurrentTrack = !currentAlbum.isEmpty
            && !bookletAlbum.isEmpty
            && currentAlbum.caseInsensitiveCompare(bookletAlbum) == .orderedSame
        withAnimation(.easeInOut(duration: 0.22)) {
            inlineBooklet = booklet
        }
    }

    private func closeInlineBooklet() {
        inlineBookletFollowsCurrentTrack = false
        withAnimation(.easeInOut(duration: 0.2)) {
            inlineBooklet = nil
        }
    }

    private func launchSonicBridge(from seed: String) {
        bridgeFromQuery = seed
        bridgeTriggerToken += 1
        splitNavPath = nil
        closeInlineBooklet()
        selectedTab = .search
    }

    private var resolvedLeftPaneWidth: CGFloat {
        // Harmonious ~37% split matching PWA tablet proportions (~448pt on 11" iPad, ~504pt on 13" iPad Pro)
        min(504, max(432, round(totalWidth * 0.37)))
    }

    var body: some View {
        let leftPaneWidth = resolvedLeftPaneWidth

        HStack(spacing: 0) {
            NowPlayingPaneView(
                session: session,
                isModalSheet: false,
                isDesktopSplit: true,
                isMotionSuppressed: isTVModePresented,
                onOpenTVMode: nil,
                onNavigateToAlbum: { album in
                    closeInlineBooklet()
                    splitNavPath = album
                },
                onLaunchSonicBridge: { seed in
                    launchSonicBridge(from: seed)
                }
            )
            .frame(width: leftPaneWidth)

            Rectangle()
                .fill(OLEDTheme.hairlineBorder)
                .frame(width: 1)
                .ignoresSafeArea()

            ZStack {
                VStack(spacing: 0) {
                    desktopNavHeader

                    Divider().background(OLEDTheme.hairlineBorder)

                    NavigationStack {
                        Group {
                            switch selectedTab {
                            case .queue:
                                QueueContentView(session: session, isDesktopSplit: true, onLaunchSonicBridge: launchSonicBridge)
                            case .library:
                                LibraryContentView(session: session, isDesktopSplit: true, onLaunchSonicBridge: launchSonicBridge)
                            case .playlists:
                                PlaylistsContentView(session: session, isDesktopSplit: true, onLaunchSonicBridge: launchSonicBridge)
                            case .home:
                                HomeFeedContentView(
                                    session: session,
                                    showEmbeddedPlayerCard: false,
                                    showBrandHeaderLogo: false,
                                    onOpenNowPlaying: {},
                                    onLaunchSonicBridge: launchSonicBridge,
                                    onSelectGenreQuery: { query in
                                        searchText = query
                                        genreSearchTriggerToken += 1
                                        splitNavPath = nil
                                        closeInlineBooklet()
                                        selectedTab = .search
                                    }
                                )
                            case .search:
                                SearchAndAIContentView(
                                    session: session,
                                    searchText: $searchText,
                                    bridgeFromQuery: $bridgeFromQuery,
                                    bridgeTriggerToken: bridgeTriggerToken,
                                    genreTriggerToken: genreSearchTriggerToken,
                                    isDesktopSplit: true
                                )
                            }
                        }
                        .environment(\.amrIsTabVisible, !isTVModePresented && inlineBooklet == nil)
                        .navigationDestination(item: $splitNavPath) { album in
                            AlbumDetailView(
                                session: session,
                                album: album,
                                onLaunchSonicBridge: launchSonicBridge
                            )
                        }
                    }
                }

                if let inlineBooklet {
                    InlineBookletPaneView(
                        booklet: inlineBooklet,
                        transport: session.currentTransport,
                        session: session,
                        onClose: closeInlineBooklet
                    )
                    .transition(.opacity)
                    .zIndex(10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(OLEDTheme.pureBlack)
        }
        .environment(\.openInlineBooklet, showInlineBooklet)
        .background(OLEDTheme.pureBlack.ignoresSafeArea())
        .onChange(of: session.currentTrackBooklet?.albumName) { _, _ in
            guard inlineBooklet != nil,
                  inlineBookletFollowsCurrentTrack,
                  let updated = session.currentTrackBooklet,
                  updated.isAvailable else {
                return
            }
            inlineBooklet = updated
        }
#if DEBUG
        .task(id: session.currentTrackBooklet?.albumName ?? "") {
            guard inlineBooklet == nil,
                  ProcessInfo.processInfo.arguments.contains("--open-booklet") else {
                return
            }
            if let current = session.currentTrackBooklet, current.isAvailable {
                showInlineBooklet(current)
            } else if let track = session.playerStatus.track, !track.album.isEmpty {
                let fetched = await session.cachedOrFetchBooklet(
                    albumId: track.extractedCatalogAlbumId,
                    album: track.album,
                    artist: track.artist,
                    trackName: track.name
                )
                if let fetched, fetched.isAvailable {
                    showInlineBooklet(fetched)
                }
            }
        }
#endif
    }

    private var desktopNavHeader: some View {
        let rightPaneWidth = max(0, totalWidth - resolvedLeftPaneWidth)
        let compactNav = rightPaneWidth < 740
        let tabFontSize: CGFloat = compactNav ? 13 : 13.5

        return HStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(MainShellView.ShellTab.allCases, id: \.self) { pane in
                        let isActive = selectedTab == pane
                        Button {
                            HapticsManager.selection()
                            splitNavPath = nil
                            selectedTab = pane
                        } label: {
                            Text(pane.title)
                                .font(.system(size: tabFontSize, weight: .medium))
                                .foregroundStyle(isActive ? OLEDTheme.primaryText : OLEDTheme.secondaryText)
                                .padding(.horizontal, compactNav ? 13 : 16)
                                .frame(minHeight: 38)
                                .background(
                                    isActive ? OLEDTheme.surfaceCard : Color.clear,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(isActive ? OLEDTheme.hairlineBorder : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 8) {
                if (session.isDemoMode || (session.deviceAuth?.allowLibraryModification ?? true)), let wled = session.wledSettings, wled.enabled {
                    WLEDModeMenuButton(
                        normalizedMode: wled.normalizedMode,
                        idleSleeping: wled.idleSleeping,
                        style: .desktopPill
                    ) { chosenMode in
                        Task { await session.updateWLEDSettings(mode: chosenMode) }
                    }
                    .equatable()
                }

                Button {
                    HapticsManager.tap()
                    onOpenTVMode()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tv")
                            .font(.system(size: 13, weight: .semibold))
                        Text(AMRLocalization.string("tv.standby_short", en: "StandBy TV", ru: "ТВ-режим"))
                            .font(.system(size: 12, weight: .semibold))
                            .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .foregroundStyle(OLEDTheme.primaryText)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Color.white.opacity(0.08), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("tv.standby", en: "StandBy TV", ru: "ТВ-режим StandBy"))
            }
            .fixedSize()
        }
        .padding(.horizontal, totalWidth >= 1180 ? 28 : 20)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .background(OLEDTheme.surfaceBase)
    }
}
