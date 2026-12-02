import AMRKit
import SwiftUI
import UIKit

/// Responsive connected shell supporting:
/// 1. iPhone Portrait: PWA-aligned bottom tabs (`Сейчас`, `Главная`, `Плейлисты`, `Медиатека`, `Очередь`, `Поиск`) with full-screen `Сейчас` tab and no floating mini-player modal
/// 2. iPhone Landscape: Automatic Compact StandBy ("урезанный ТВ режим") w/ Wake Lock
/// 3. iPad Landscape: Left Player Deck + Right Library / Queue / Booklet / Home / AI Workspace
/// 4. Fullscreen StandBy / TV Mode modal from any orientation
public struct MainShellView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Bindable var session: AMRSessionStore

    #if DEBUG
    @State private var selectedTab: ShellTab = ProcessInfo.processInfo.arguments.contains("--tab-player") ? .nowPlaying : .home
    @State private var showSignalPathSheet = ProcessInfo.processInfo.arguments.contains("--open-signal")
    @State private var showTVMode = ProcessInfo.processInfo.arguments.contains("--open-tv")
    #else
    @State private var selectedTab: ShellTab = .home
    @State private var showSignalPathSheet = false
    @State private var showTVMode = false
    #endif
    @State private var searchText: String = ""
    @State private var bridgeFromQuery: String = "Acoustic Jazz"
    @State private var bridgeTriggerToken: Int = 0
    @State private var pushedAlbumFromPlayer: AlbumInfo?
    @State private var bottomDockHeight: CGFloat = 62
    @State private var loadedTabs: Set<ShellTab> = [.home]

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

    public init(session: AMRSessionStore) {
        self.session = session
    }

    private enum ShellTab: Hashable {
        case nowPlaying
        case home
        case playlists
        case library
        case queue
        case search
    }

    private var isIPadDevice: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    public var body: some View {
        GeometryReader { geo in
            let isIPadLandscape = isIPadDevice
                && horizontalSizeClass == .regular
                && geo.size.width > geo.size.height
            let isCompactMobileLandscape = !isIPadDevice
                && (verticalSizeClass == .compact || (geo.size.width > geo.size.height && geo.size.height <= 540))

            Group {
                if isIPadLandscape {
                    IPadSplitShellView(
                        session: session,
                        totalWidth: geo.size.width,
                        isTVModePresented: showTVMode,
                        searchText: $searchText,
                        bridgeFromQuery: $bridgeFromQuery,
                        onOpenTVMode: { showTVMode = true }
                    )
                } else if isCompactMobileLandscape {
                    TVModeView(
                        session: session,
                        isCompactMobileLandscape: true,
                        onClose: nil,
                        onExpandToFullTV: nil
                    )
                } else {
                    portraitTabShell
                }
            }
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
        }
        .task(id: session.playerStatus.track?.artworkUrl ?? "") {
            let path = session.playerStatus.track?.artworkUrl ?? ""
            guard let bundledName = ArtworkCacheManager.bundledAssetName(for: path),
                  let cgImage = UIImage(named: bundledName)?.cgImage else {
                return
            }
            await session.extractLocalVisionPaletteIfNeeded(from: cgImage, artworkPath: path)
        }
        .overlay(alignment: .top) {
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
        .animation(.easeInOut(duration: 0.22), value: session.toastMessage ?? session.bannerError)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("AMRDeepLinkOpenNotification"))) { note in
            guard let target = note.object as? String else { return }
            switch target {
            case "standby", "tv":
                showTVMode = true
            case "signal", "dsp":
                showSignalPathSheet = true
            default:
                break
            }
        }
    }

    private var portraitTabShell: some View {
        ZStack {
            tabLayer(for: .nowPlaying) {
                NowPlayingPaneView(
                    session: session,
                    isModalSheet: false,
                    isMotionSuppressed: showTVMode,
                    onOpenTVMode: isIPadDevice ? { showTVMode = true } : nil,
                    onNavigateToAlbum: { album in
                        pushedAlbumFromPlayer = album
                    },
                    onLaunchSonicBridge: { seed in
                        bridgeFromQuery = seed
                        bridgeTriggerToken += 1
                        selectedTab = .search
                    }
                )
            }

                tabLayer(for: .home) {
                NavigationStack {
                    HomeFeedContentView(
                        session: session,
                        showEmbeddedPlayerCard: false,
                        showBrandHeaderLogo: true,
                        onOpenNowPlaying: { selectedTab = .nowPlaying },
                        onLaunchSonicBridge: { seed in
                            bridgeFromQuery = seed
                            bridgeTriggerToken += 1
                            selectedTab = .search
                        },
                        onSelectGenreQuery: { query in
                            searchText = query
                            selectedTab = .search
                        }
                    )
                }
            }

            tabLayer(for: .playlists) {
                NavigationStack {
                    PlaylistsContentView(session: session) { seed in
                        bridgeFromQuery = seed
                        bridgeTriggerToken += 1
                        selectedTab = .search
                    }
                }
            }

            tabLayer(for: .library) {
                NavigationStack {
                    LibraryContentView(session: session) { seed in
                        bridgeFromQuery = seed
                        bridgeTriggerToken += 1
                        selectedTab = .search
                    }
                }
            }

            tabLayer(for: .queue) {
                NavigationStack {
                    QueueContentView(session: session) { seed in
                        bridgeFromQuery = seed
                        bridgeTriggerToken += 1
                        selectedTab = .search
                    }
                }
            }

            tabLayer(for: .search) {
                NavigationStack {
                    SearchAndAIContentView(
                        session: session,
                        searchText: $searchText,
                        bridgeFromQuery: $bridgeFromQuery,
                        bridgeTriggerToken: bridgeTriggerToken,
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
            PWABottomTabBar(
                items: pwaTabDescriptors,
                selectedTab: $selectedTab
            )
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { newHeight in
                if abs(bottomDockHeight - newHeight) > 0.5 {
                    bottomDockHeight = newHeight
                }
            }
        }
#if DEBUG
        .task {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--tab-player") || args.contains("--tab-now-playing") {
                selectedTab = .nowPlaying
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
                tab: .nowPlaying,
                title: AMRLocalization.string("tab.now_playing", en: "Now Playing", ru: "Сейчас"),
                systemImage: "play.circle.fill"
            ),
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
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isActive = selectedTab == tab
        if isActive || loadedTabs.contains(tab) {
            content()
                .environment(\.amrIsTabVisible, isActive)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(isActive ? 1 : 0)
                .allowsHitTesting(isActive)
                .zIndex(isActive ? 1 : 0)
                .accessibilityHidden(!isActive)
        }
    }
}

private struct PWATabDescriptor<TabID: Hashable> {
    let tab: TabID
    let title: String
    let systemImage: String
}

/// Custom 6-tab PWA bottom dock so iOS never overflows Queue and Search into a "More" tab.
private struct PWABottomTabBar<TabID: Hashable>: View {
    let items: [PWATabDescriptor<TabID>]
    @Binding var selectedTab: TabID
    @Namespace private var selectionNamespace
    @State private var isKeyboardVisible = false

    var body: some View {
        Group {
            if isKeyboardVisible {
                Color.clear
                    .frame(width: 0, height: 0)
            } else {
                HStack(spacing: 0) {
                    ForEach(items, id: \.tab) { item in
                        tabButton(for: item)
                    }
                }
                .padding(3)
                .glassEffect(.regular.tint(Color.black.opacity(0.35)).interactive(), in: Capsule())
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                .padding(.horizontal, 6)
                .padding(.top, 4)
                .padding(.bottom, 2)
            }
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
                    .font(.system(size: 16.5, weight: isSelected ? .semibold : .medium))
                    .symbolRenderingMode(.monochrome)
                    .frame(height: 19)

                Text(item.title)
                    .font(.system(size: 9, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .allowsTightening(true)
            }
            .foregroundStyle(isSelected ? OLEDTheme.primaryText : OLEDTheme.primaryText.opacity(0.58))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 3)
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
    @Binding var searchText: String
    @Binding var bridgeFromQuery: String
    let onOpenTVMode: () -> Void

    @State private var rightPane: RightWorkspacePane = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--tab-playlists") { return .playlists }
        if args.contains("--tab-library") { return .library }
        if args.contains("--tab-queue") { return .queue }
        if args.contains("--tab-search") { return .search }
        #endif
        return .home
    }()
    @State private var splitNavPath: AlbumInfo?
    @State private var bridgeTriggerToken: Int = 0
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
        rightPane = .search
    }

    private enum RightWorkspacePane: String, CaseIterable {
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
            case .search: return AMRLocalization.string("tab.search.short", en: "Search", ru: "Поиск")
            }
        }
    }

    var body: some View {
        // Match PWA desktop `.player-panel` (~420px / ~30.5% on 13" iPad) vs ~70% workspace panel
        let leftPaneWidth: CGFloat = totalWidth >= 1160 ? 420 : max(360, min(420, totalWidth * 0.34))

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
                            switch rightPane {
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
                                        splitNavPath = nil
                                        closeInlineBooklet()
                                        rightPane = .search
                                    }
                                )
                            case .search:
                                SearchAndAIContentView(
                                    session: session,
                                    searchText: $searchText,
                                    bridgeFromQuery: $bridgeFromQuery,
                                    bridgeTriggerToken: bridgeTriggerToken,
                                    isDesktopSplit: true
                                )
                            }
                        }
                        .navigationDestination(item: $splitNavPath) { album in
                            AlbumDetailView(session: session, album: album)
                        }
                    }
                }

                if let inlineBooklet {
                    InlineBookletPaneView(
                        booklet: inlineBooklet,
                        transport: session.currentTransport,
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
                    albumId: track.catalogId,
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
        let rightPaneWidth = max(0, totalWidth - (totalWidth >= 1160 ? 420 : max(360, min(420, totalWidth * 0.34))))
        let compactNav = rightPaneWidth < 740
        let tabFontSize: CGFloat = compactNav ? 13 : 13.5

        return HStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(RightWorkspacePane.allCases, id: \.self) { pane in
                        let isActive = rightPane == pane
                        Button {
                            HapticsManager.selection()
                            splitNavPath = nil
                            rightPane = pane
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

                Button {
                    HapticsManager.tap()
                    onOpenTVMode()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tv")
                            .font(.system(size: 13, weight: .semibold))
                        Text(verbatim: "StandBy TV")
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
