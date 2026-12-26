import AMRKit
import SwiftUI

/// Fullscreen StandBy / Apple TV OLED HUD matching `AMRMac` PWA (`#standby-tv-overlay`),
/// including live clock, quality/spectral/DR pills, 2-column stage, AI track vibe + booklet actions,
/// 32-band monochrome RTA backdrop, and full Queue / Library Poster Tiles / AI Vibe Tag Cloud overlays.
public struct TVModeView: View {
    @Bindable var session: AMRSessionStore
    public let isCompactMobileLandscape: Bool
    public let onClose: (() -> Void)?
    public let onExpandToFullTV: (() -> Void)?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("amr.standby.visualMode") private var storedVisualModeRaw: String = StandByVisualMode.rta.rawValue
    @AppStorage("amr.standby.oledProtection") private var oledProtectionEnabled: Bool = true
    @State private var activeDrawer: StandByDrawer?
    @State private var showSignalPath = false
    @State private var presentedBooklet: BookletInfo?
    @State private var showTrackActions = false
    @State private var oledOrbitStep: Int = 0
    @State private var lastInteractionAt: Date = Date()
    @State private var isAutoDimmed: Bool = false
    @State private var isTopChromeVisible: Bool = true
    @State private var isDisplayMenuOpen: Bool = false

    private enum StandByVisualMode: String, CaseIterable {
        case rta
        case minimal

        var icon: String {
            switch self {
            case .rta: return "chart.bar.fill"
            case .minimal: return "moon.stars"
            }
        }

        var displayName: String {
            switch self {
            case .rta: return AMRLocalization.string("standby.viz.rta", en: "32-Band RTA", ru: "32-полосный RTA")
            case .minimal: return AMRLocalization.string("standby.viz.minimal", en: "Minimal OLED", ru: "Минимализм OLED")
            }
        }
    }

    private var visualMode: StandByVisualMode {
        StandByVisualMode(rawValue: storedVisualModeRaw) ?? .rta
    }

    private var oledPixelShift: CGSize {
        guard oledProtectionEnabled else { return .zero }
        let angle = Double(oledOrbitStep % 24) * (.pi / 12.0)
        return CGSize(width: cos(angle) * 4.0, height: sin(angle * 2.0) * 3.0)
    }

    private func registerStandByInteraction() {
        lastInteractionAt = Date()
        if isAutoDimmed || !isTopChromeVisible {
            withAnimation(.easeOut(duration: 0.25)) {
                isAutoDimmed = false
                isTopChromeVisible = true
            }
        }
    }
    @State private var isDraggingVolume = false
    @State private var localVolumeDraft: Double = 0
    @State private var isDraggingScrubber = false
    @State private var localScrubDraft: Double = 0
    @GestureState private var isScrubTouchActive = false
    @GestureState private var isVolumeTouchActive = false
    @State private var isCuratingVibe = false
    @State private var isLoadingBooklet = false
    @State private var isReorderingTVQueue = false
    @State private var aiPoolRotation = 0
    @State private var tvToast: String?
    @State private var showTVLibraryConfigSheet = false

    private enum StandByDrawer: Equatable {
        case queue
        case library
        case aiMood
    }

    private enum QueueRowRole {
        case history
        case current
        case upcoming
    }

    public init(
        session: AMRSessionStore,
        isCompactMobileLandscape: Bool = false,
        onClose: (() -> Void)? = nil,
        onExpandToFullTV: (() -> Void)? = nil
    ) {
        self.session = session
        self.isCompactMobileLandscape = isCompactMobileLandscape
        self.onClose = onClose
        self.onExpandToFullTV = onExpandToFullTV
    }

    private var isRegularLandscape: Bool {
        !isCompactMobileLandscape && horizontalSizeClass == .regular
    }

    private var isBitPerfect: Bool {
        session.playerStatus.isBitPerfect ?? true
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

    private var upcomingOffsetInStore: Int {
        let base: [TrackInfo]
        if !session.queue.upcomingTracks.isEmpty {
            base = session.queue.upcomingTracks
        } else {
            let idx = session.queue.currentIndex
            guard idx + 1 < session.queue.tracks.count else { return 0 }
            base = Array(session.queue.tracks[(idx + 1)...])
        }
        if let cur = resolvedCurrentTrack,
           let first = base.first,
           first.name == cur.name && first.artist == cur.artist {
            return 1
        }
        return 0
    }

    private var resolvedUpcomingTracks: [TrackInfo] {
        var upcoming: [TrackInfo]
        if !session.queue.upcomingTracks.isEmpty {
            upcoming = session.queue.upcomingTracks
        } else {
            let idx = session.queue.currentIndex
            if idx + 1 < session.queue.tracks.count {
                upcoming = Array(session.queue.tracks[(idx + 1)...])
            } else {
                return []
            }
        }
        if upcomingOffsetInStore == 1 && !upcoming.isEmpty {
            upcoming.removeFirst()
        }
        return upcoming
    }

    private var isStageCoveredOrInactive: Bool {
        activeDrawer != nil
            || showSignalPath
            || presentedBooklet != nil
            || showTrackActions
            || showTVLibraryConfigSheet
            || !session.isSceneForeground
    }

    fileprivate static func isVisibleStandbyPlaylistName(_ rawName: String) -> Bool {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        let hiddenInternalNames: Set<String> = [
            "amr queue", "очередь amr",
            "amr buffer", "буфер amr",
            "amr temp", "amr staging",
            "music", "музыка", "library", "медиатека"
        ]
        return !hiddenInternalNames.contains(lower)
    }

    private var upcomingQueueCount: Int {
        resolvedUpcomingTracks.count
    }

    private var shouldKeepScreenAwake: Bool {
        switch session.connectionState {
        case .connected, .demo:
            return session.playerStatus.isPlaying || isCuratingVibe
        case .connecting, .authenticating, .awaitingApproval, .reconnecting, .disconnected, .failed:
            return false
        }
    }

    public var body: some View {
        ZStack {
            OLEDTheme.pureBlack.ignoresSafeArea()
            AmbientBackdropView(ambientRGB: session.ambientRGB, style: .tvAtmospheric)
                .opacity(visualMode == .minimal ? 0.35 : 1.0)

            // Isolated live visualization backdrop (32-band RTA / Minimal OLED)
            if visualMode == .rta {
                LiveStandbyRTABackdropView(
                    session: session,
                    isCompactMobileLandscape: isCompactMobileLandscape,
                    isPaused: isStageCoveredOrInactive
                )
                .amrObserveSpectralRTA(session: session)
            }

            Group {
                if isCompactMobileLandscape {
                    compactMobileLandscapeStage
                } else {
                    fullStandbyLandscapeStage
                }
            }
            .offset(oledPixelShift)
            .opacity(isAutoDimmed ? 0.68 : 1.0)
            .animation(.easeInOut(duration: 1.8), value: oledOrbitStep)
            .animation(.easeInOut(duration: 0.6), value: isAutoDimmed)

            if let activeDrawer {
                drawerOverlay(activeDrawer)
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            }

            if let tvToast {
                VStack {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(OLEDTheme.violetDSP)
                        Text(tvToast)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color(red: 28 / 255, green: 28 / 255, blue: 34 / 255).opacity(0.92), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .shadow(color: .black.opacity(0.55), radius: 20, y: 8)
                    .padding(.top, 22)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(50)
            }
        }
        .statusBarHidden(true)
        .simultaneousGesture(
            TapGesture().onEnded {
                registerStandByInteraction()
            }
        )
        .task {
            // Tandem OLED burn-in protection (pixel orbit every 60s + 5-min auto-dim) & 6s top-chrome auto-hide
            var tickCount = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { break }
                tickCount += 1
                let idleSeconds = Date().timeIntervalSince(lastInteractionAt)
                if activeDrawer == nil && !showSignalPath && presentedBooklet == nil && !showTrackActions && !showTVLibraryConfigSheet && !isDisplayMenuOpen {
                    if idleSeconds >= 6 && isTopChromeVisible {
                        withAnimation(.easeInOut(duration: 0.45)) {
                            isTopChromeVisible = false
                        }
                    }
                } else if !isTopChromeVisible {
                    withAnimation(.easeOut(duration: 0.2)) {
                        isTopChromeVisible = true
                    }
                }
                if oledProtectionEnabled {
                    if tickCount % 30 == 0 {
                        oledOrbitStep &+= 1
                    }
                    if activeDrawer == nil && idleSeconds >= 300 {
                        if !isAutoDimmed {
                            isAutoDimmed = true
                        }
                    }
                } else if isAutoDimmed {
                    isAutoDimmed = false
                }
            }
        }
        .amrKeepScreenAwake(when: shouldKeepScreenAwake)
        .amrModalToastOverlay(session: session)
        .sheet(
            isPresented: Binding(
                get: { !isCompactMobileLandscape && showSignalPath },
                set: { showSignalPath = $0 }
            )
        ) {
            SignalPathSheetView(session: session)
                .pwaSignalPathSheetPresentation()
        }
        .sheet(item: $presentedBooklet) { booklet in
            BookletSheetView(booklet: booklet, transport: session.currentTransport, session: session)
                .environment(\.openInlineBooklet, nil)
        }
        .sheet(isPresented: $showTrackActions) {
            if let track = session.playerStatus.track {
                TrackActionsSheetView(session: session, track: track)
                    .environment(\.openInlineBooklet, nil)
            }
        }
        .sheet(isPresented: $showTVLibraryConfigSheet) {
            StandByLibraryConfigSheet(session: session)
        }
    }

    // MARK: - Full PWA StandBy / TV Landscape Stage

    private var fullStandbyLandscapeStage: some View {
        GeometryReader { geo in
            let horizontalPad: CGFloat = min(72, max(24, geo.size.width * 0.05))
            let verticalPad: CGFloat = min(48, max(20, geo.size.width * 0.035))

            VStack(spacing: 0) {
                standbyTopBar
                    .padding(.horizontal, horizontalPad)
                    .padding(.top, verticalPad)

                Spacer(minLength: 16)

                if geo.size.width > geo.size.height * 0.92 {
                    fullLandscapeTwoColumnContent(in: geo.size)
                        .frame(maxWidth: 1500)
                        .padding(.horizontal, horizontalPad)
                } else {
                    fullPortraitStageContent(in: geo.size)
                        .padding(.horizontal, horizontalPad)
                }

                Spacer(minLength: 16)
            }
            .padding(.bottom, verticalPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func fullLandscapeTwoColumnContent(in containerSize: CGSize) -> some View {
        // Matches PWA .standby-content 2x2 CSS grid:
        // Row 1 Col 2 = badges; Row 2 Col 1 = artwork; Row 2 Col 2 = meta column sized to artwork height
        // with space-between so Headings, Scrubber, Controls, and Volume distribute evenly.
        let artSide = min(460, max(290, min(containerSize.height * 0.46, containerSize.width * 0.36)))
        let titleSize: CGFloat = min(50, max(24, containerSize.width * 0.032))
        let artistSize: CGFloat = min(30, max(17, containerSize.width * 0.020))
        let albumSize: CGFloat = min(19, max(13.5, containerSize.width * 0.013))
        let colGap: CGFloat = min(72, max(32, containerSize.width * 0.044))
        let rowGap: CGFloat = min(16, max(10, containerSize.height * 0.015))
        let metaGap: CGFloat = min(16, max(10, containerSize.height * 0.013))

        return VStack(alignment: .leading, spacing: rowGap) {
            HStack(alignment: .center, spacing: colGap) {
                Color.clear
                    .frame(width: artSide, height: 1)

                standbyBadgesRow(compact: false)
                    .frame(maxWidth: 780, alignment: .leading)
            }

            HStack(alignment: .center, spacing: colGap) {
                ZStack {
                    ArtworkImageView(
                        artworkPath: session.playerStatus.track?.resolvedArtworkPath,
                        transport: session.currentTransport,
                        cornerRadius: 26,
                        fallbackSymbol: "hifispeaker.fill",
                        trackSignature: session.playerStatus.track?.canonicalTrackSignature
                    )

                    if !isStageCoveredOrInactive, let motionURL = session.currentMotionArtworkURL {
                        MotionArtworkOverlayView(
                            videoURL: motionURL,
                            headers: session.currentMotionArtworkHeaders,
                            isPlaying: session.playerStatus.isPlaying,
                            cornerRadius: 26,
                            showBadge: true
                        )
                    }
                }
                .frame(width: artSide, height: artSide)
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.75), radius: 34, y: 18)

                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(session.playerStatus.track?.name ?? AMRLocalization.string("player.not_playing", en: "Not Playing", ru: "Не исполняется"))
                            .font(.system(size: titleSize, weight: .bold))
                            .tracking(-0.7)
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.78)
                            .shadow(color: .black.opacity(0.45), radius: 14, y: 4)

                        Text(session.playerStatus.track?.artist ?? "Apple Music")
                            .font(.system(size: artistSize, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.84))
                            .lineLimit(1)

                        if let album = session.playerStatus.track?.album, !album.isEmpty {
                            Text(album)
                                .font(.system(size: albumSize, weight: .medium))
                                .foregroundStyle(.white.opacity(0.54))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: metaGap)

                    standbyScrubber(height: 8)

                    Spacer(minLength: metaGap)

                    standbyControlsRow(compact: false)

                    if session.playerStatus.isVolumeControlAvailable {
                        Spacer(minLength: metaGap)

                        standbyVolumeBar(compact: false)
                    }
                }
                .frame(maxWidth: 780, minHeight: artSide, maxHeight: max(artSide, 345), alignment: .leading)
            }
        }
    }

    private func fullPortraitStageContent(in containerSize: CGSize) -> some View {
        let artSide = min(max(220, containerSize.height * 0.36), max(220, containerSize.width * 0.72))

        return VStack(spacing: 20) {
            standbyBadgesRow(compact: false)

            ZStack {
                ArtworkImageView(
                    artworkPath: session.playerStatus.track?.resolvedArtworkPath,
                    transport: session.currentTransport,
                    cornerRadius: 20,
                    fallbackSymbol: "hifispeaker.fill",
                    trackSignature: session.playerStatus.track?.canonicalTrackSignature
                )

                if !isStageCoveredOrInactive, let motionURL = session.currentMotionArtworkURL {
                    MotionArtworkOverlayView(
                        videoURL: motionURL,
                        headers: session.currentMotionArtworkHeaders,
                        isPlaying: session.playerStatus.isPlaying,
                        cornerRadius: 20
                    )
                }
            }
            .frame(width: artSide, height: artSide)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.75), radius: 28, y: 14)

            VStack(spacing: 5) {
                Text(session.playerStatus.track?.name ?? AMRLocalization.string("player.not_playing", en: "Not Playing", ru: "Не исполняется"))
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(session.playerStatus.track?.artist ?? "Apple Music")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(1)
                if let album = session.playerStatus.track?.album, !album.isEmpty {
                    Text(album)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.52))
                        .lineLimit(1)
                }
            }

            standbyScrubber(height: 8)
            standbyControlsRow(compact: true)

            if session.playerStatus.isVolumeControlAvailable {
                standbyVolumeBar(compact: false)
            }
        }
        .frame(maxWidth: 640)
    }

    // MARK: - Top Bar

    private var standbyTopBar: some View {
        HStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(spacing: 12) {
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.system(size: isRegularLandscape ? 32 : 24, weight: .bold).monospacedDigit())
                        .tracking(-0.8)
                        .foregroundStyle(.white.opacity(0.92))

                    if session.playerStatus.isClockSyncedDsp == true {
                        Text(verbatim: "BIT-PERFECT")
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(OLEDTheme.emerald)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(OLEDTheme.emerald.opacity(0.14), in: Capsule())
                            .overlay(Capsule().stroke(OLEDTheme.emerald.opacity(0.35), lineWidth: 1))
                    }
                }
            }

            Spacer()

            HStack(spacing: 10) {
                let displayMenuNodes: [AMRStableMenuNode] = {
                    var sections: [AMRStableMenuNode] = [
                        .section(
                            title: AMRLocalization.string("standby.viz.menu_title", en: "Visualization", ru: "Визуализация"),
                            children: StandByVisualMode.allCases.map { mode in
                                .item(
                                    id: "viz:\(mode.rawValue)",
                                    title: mode.displayName,
                                    systemImage: mode.icon,
                                    isSelected: mode == visualMode
                                )
                            }
                        )
                    ]

                    if let wled = session.wledSettings, wled.enabled,
                       (session.isDemoMode || (session.deviceAuth?.allowLibraryModification ?? true)) {
                        sections.append(
                            .submenu(
                                title: AMRLocalization.string("wled.menu_a11y", en: "WLED Ambilight", ru: "Подсветка WLED"),
                                systemImage: wled.normalizedMode == "off" ? "lightbulb.slash" : "lightbulb.led.fill",
                                children: WLEDMode.allCases.map { mode in
                                    .item(
                                        id: "wled:\(mode.rawValue)",
                                        title: mode.localizedTitle,
                                        isSelected: mode.rawValue == wled.normalizedMode
                                    )
                                }
                            )
                        )
                    }

                    sections.append(
                        .section(
                            title: AMRLocalization.string("standby.oled.section", en: "Tandem OLED Shield", ru: "Защита OLED"),
                            children: [
                                .item(
                                    id: "oled:toggle",
                                    title: AMRLocalization.string("standby.oled.toggle", en: "Pixel Shift & Auto-Dim", ru: "Сдвиг пикселей и автозатемнение"),
                                    systemImage: oledProtectionEnabled ? "checkmark.shield.fill" : "shield",
                                    isSelected: oledProtectionEnabled
                                )
                            ]
                        )
                    )
                    return sections
                }()

                AMRStableNativeMenuButton(
                    nodes: displayMenuNodes,
                    accessibilityLabel: AMRLocalization.string("standby.display_settings", en: "Display & Ambilight Settings", ru: "Настройки экрана и подсветки"),
                    onPresentationChanged: { isOpen in
                        isDisplayMenuOpen = isOpen
                        registerStandByInteraction()
                    },
                    onSelect: { actionId in
                        registerStandByInteraction()
                        if actionId.hasPrefix("viz:") {
                            let raw = String(actionId.dropFirst(4))
                            withAnimation(.easeInOut(duration: 0.25)) {
                                storedVisualModeRaw = raw
                            }
                        } else if actionId.hasPrefix("wled:") {
                            let mode = String(actionId.dropFirst(5))
                            Task { await session.updateWLEDSettings(mode: mode) }
                        } else if actionId == "oled:toggle" {
                            oledProtectionEnabled.toggle()
                        }
                    }
                ) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color(red: 26 / 255, green: 26 / 255, blue: 36 / 255).opacity(0.86), in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
                }

                if session.isAICuratorEnabled {
                    standbyAIPillButton {
                        HapticsManager.tap()
                        registerStandByInteraction()
                        withAnimation(.easeOut(duration: 0.2)) { activeDrawer = .aiMood }
                    }
                }

                Button {
                    HapticsManager.tap()
                    registerStandByInteraction()
                    withAnimation(.easeOut(duration: 0.2)) { activeDrawer = .queue }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(AMRLocalization.string("tab.queue", en: "Queue", ru: "Очередь"))
                            .font(.system(size: 13.5, weight: .semibold))
                        if upcomingQueueCount > 0 {
                            Text(verbatim: "\(upcomingQueueCount)")
                                .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                                .padding(.horizontal, 6.5)
                                .frame(minWidth: 20)
                                .frame(height: 20)
                                .background(Color.white.opacity(0.16), in: Capsule())
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(Color(red: 26 / 255, green: 26 / 255, blue: 36 / 255).opacity(0.86), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                }
                .buttonStyle(.plain)

                standbyPillButton(
                    icon: "square.grid.2x2",
                    title: AMRLocalization.string("tab.library", en: "Library", ru: "Медиатека")
                ) {
                    registerStandByInteraction()
                    withAnimation(.easeOut(duration: 0.2)) { activeDrawer = .library }
                }

                if let onClose {
                    standbyCircleButton(
                        icon: "xmark",
                        size: 40,
                        accessibilityLabel: AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")
                    ) {
                        onClose()
                    }
                } else if let onExpandToFullTV {
                    standbyCircleButton(
                        icon: "arrow.up.left.and.arrow.down.right",
                        size: 40,
                        accessibilityLabel: AMRLocalization.string("tv.standby", en: "StandBy TV", ru: "ТВ-режим StandBy")
                    ) {
                        onExpandToFullTV()
                    }
                }
            }
            .opacity(isTopChromeVisible ? 1 : 0)
            .allowsHitTesting(isTopChromeVisible)
            .animation(.easeInOut(duration: 0.35), value: isTopChromeVisible)
        }
    }

    private func standbyAIPillButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(OLEDTheme.violetDSP)
                Text(AMRLocalization.string("tv.ai", en: "AI Mood", ru: "ИИ-подбор"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 191 / 255, green: 90 / 255, blue: 242 / 255).opacity(0.24),
                        Color(red: 94 / 255, green: 92 / 255, blue: 230 / 255).opacity(0.24)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(Color(red: 191 / 255, green: 90 / 255, blue: 242 / 255).opacity(0.48), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Signal Path, Spectral & DR Badges Row

    @ViewBuilder
    private func standbyBadgesRow(compact: Bool = false) -> some View {
        if compact {
            ViewThatFits(in: .horizontal) {
                standbyBadgesHStack(compact: true, conciseVerdict: false, allowScaleDown: false)
                standbyBadgesHStack(compact: true, conciseVerdict: true, allowScaleDown: true)
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                standbyBadgesHStack(compact: false, conciseVerdict: false, allowScaleDown: false)
            }
        }
    }

    private func standbyBadgesHStack(
        compact: Bool,
        conciseVerdict: Bool,
        allowScaleDown: Bool
    ) -> some View {
        let pillHeight: CGFloat = compact ? 28 : 30
        let hPad: CGFloat = compact ? 10 : 12
        let fontSize: CGFloat = compact ? 10.5 : 11.5
        let minScale: CGFloat = allowScaleDown ? 0.80 : 1.0

        return HStack(spacing: compact ? 6 : 8) {
            Button {
                guard !isCompactMobileLandscape else { return }
                HapticsManager.tap()
                showSignalPath = true
            } label: {
                let accent = isBitPerfect ? OLEDTheme.emerald : OLEDTheme.amberWarn
                HStack(spacing: compact ? 5 : 7) {
                    Image(systemName: "cpu")
                        .font(.system(size: compact ? 11 : 12, weight: .bold))
                        .foregroundStyle(accent)
                    Text(
                        (isBitPerfect ? "BIT-PERFECT · " : "DSP · ")
                        + session.playerStatus.shortQualityPill.uppercased()
                    )
                    .font(.system(size: fontSize, weight: .bold))
                    .tracking(compact ? 0.45 : 0.75)
                    .lineLimit(1)
                    .minimumScaleFactor(minScale)
                }
                .foregroundStyle(Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255))
                .padding(.horizontal, hPad)
                .frame(height: pillHeight)
                .background(Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255).opacity(0.14), in: Capsule())
                .overlay(
                    Capsule().stroke(Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255).opacity(0.40), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: !allowScaleDown, vertical: false)

            if let sa = session.liveSpectralAnalysis ?? session.playerStatus.spectralAnalysis, sa.isEnabled {
                let isPendingVerdict = sa.verdict == "analyzing" || sa.verdict == "disabled"
                let pillColor: Color = isPendingVerdict ? OLEDTheme.secondaryText : (sa.isAuthentic ? OLEDTheme.emerald : OLEDTheme.amberWarn)
                let resolvedVerdictText: String = {
                    guard conciseVerdict else {
                        return sa.verdictTitle.uppercased()
                    }
                    if sa.isAuthentic {
                        return sa.sampleRate > 48000 ? "TRUE HI-RES" : "TRUE LOSSLESS"
                    }
                    return sa.verdictTitle.uppercased()
                }()
                Button {
                    guard !isCompactMobileLandscape else { return }
                    HapticsManager.tap()
                    showSignalPath = true
                } label: {
                    HStack(spacing: compact ? 5 : 6) {
                        Image(systemName: "waveform")
                            .font(.system(size: compact ? 10.5 : 11, weight: .bold))
                        Text(resolvedVerdictText)
                            .font(.system(size: compact ? 10.5 : 11, weight: .bold))
                            .tracking(compact ? 0.35 : 0.6)
                            .lineLimit(1)
                            .minimumScaleFactor(minScale)
                    }
                    .foregroundStyle(pillColor)
                    .padding(.horizontal, compact ? 9 : 11)
                    .frame(height: pillHeight)
                    .background(pillColor.opacity(0.14), in: Capsule())
                    .overlay(Capsule().stroke(pillColor.opacity(0.38), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: !allowScaleDown, vertical: false)

                if let dr = sa.ttDrScore {
                    let drColor: Color = dr >= 12 ? OLEDTheme.emerald : (dr >= 8 ? Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255) : OLEDTheme.crimsonLive)
                    Button {
                        guard !isCompactMobileLandscape else { return }
                        HapticsManager.tap()
                        showSignalPath = true
                    } label: {
                        Text(verbatim: "DR\(dr)")
                            .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                            .foregroundStyle(drColor)
                            .lineLimit(1)
                            .padding(.horizontal, compact ? 8 : 10)
                            .frame(height: pillHeight)
                            .background(drColor.opacity(0.14), in: Capsule())
                            .overlay(Capsule().stroke(drColor.opacity(0.36), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .allowsHitTesting(!isCompactMobileLandscape)
    }

    // MARK: - Compact Mobile Landscape (iPhone Landscape Fallback)

    private var compactMobileLandscapeStage: some View {
        GeometryReader { geo in
            let artSize = min(max(185, geo.size.height * 0.66), max(185, min(250, geo.size.width * 0.33)))
            let showsVol = session.playerStatus.isVolumeControlAvailable

            HStack(spacing: 22) {
                ArtworkImageView(
                    artworkPath: session.playerStatus.track?.resolvedArtworkPath,
                    transport: session.currentTransport,
                    cornerRadius: 18,
                    fallbackSymbol: "hifispeaker.fill",
                    trackSignature: session.playerStatus.track?.canonicalTrackSignature
                )
                .frame(width: artSize, height: artSize)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.75), radius: 22, y: 12)

                VStack(alignment: .leading, spacing: showsVol ? 6 : 10) {
                    standbyBadgesRow(compact: true)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 3) {
                        AMRPingPongMarqueeTitle(
                            text: session.playerStatus.track?.name ?? AMRLocalization.string("player.not_playing", en: "Not Playing", ru: "Не исполняется"),
                            fontSize: 22,
                            height: 28,
                            isActive: !isStageCoveredOrInactive
                        )
                        Text(
                            [session.playerStatus.track?.artist, session.playerStatus.track?.album]
                                .compactMap { $0 }
                                .filter { !$0.isEmpty }
                                .joined(separator: " — ")
                        )
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    standbyScrubber(height: 7)

                    Spacer(minLength: 4)

                    standbyControlsRow(compact: true)

                    if showsVol {
                        Spacer(minLength: 4)

                        standbyVolumeBar(compact: true)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: artSize, maxHeight: max(artSize, 275), alignment: .leading)
            }
            .frame(maxWidth: 820)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Scrubber, Transport & Volume Controls

    private func standbyScrubber(height: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !session.playerStatus.isPlaying || isDraggingScrubber || isStageCoveredOrInactive)) { context in
            let duration = max(1.0, session.scrubberClock.duration)
            let livePos = isDraggingScrubber ? localScrubDraft : session.scrubberClock.position(at: context.date)
            let clamped = min(max(0, livePos), duration)
            let ratio = CGFloat(clamped / duration)

            VStack(spacing: 8) {
                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    let fillW = max(0, min(w, w * ratio))

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.22))
                            .frame(height: height)

                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.white, Color(red: 1, green: 55 / 255, blue: 95 / 255)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: fillW, height: height)

                        Circle()
                            .fill(Color.white)
                            .frame(width: isDraggingScrubber ? 14 : 10, height: isDraggingScrubber ? 14 : 10)
                            .shadow(color: .black.opacity(0.55), radius: 4, y: 1.5)
                            .offset(x: max(0, min(w - (isDraggingScrubber ? 14 : 10), fillW - (isDraggingScrubber ? 7 : 5))))
                    }
                    .frame(height: 28)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isScrubTouchActive) { _, state, _ in
                                state = true
                            }
                            .onChanged { value in
                                if !isDraggingScrubber {
                                    isDraggingScrubber = true
                                    session.beginScrub()
                                }
                                let pct = min(max(0, value.location.x / w), 1)
                                localScrubDraft = Double(pct) * duration
                                session.updateScrub(to: localScrubDraft)
                            }
                            .onEnded { value in
                                let pct = min(max(0, value.location.x / w), 1)
                                let target = Double(pct) * duration
                                isDraggingScrubber = false
                                Task { await session.commitScrub(to: target) }
                            }
                    )
                    .onChange(of: isScrubTouchActive) { wasActive, nowActive in
                        if wasActive && !nowActive && isDraggingScrubber {
                            isDraggingScrubber = false
                            session.cancelScrub()
                        }
                    }
                }
                .frame(height: 28)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(AMRLocalization.string("player.scrubber", en: "Playback Position", ru: "Позиция воспроизведения"))
                .accessibilityValue(formatTime(clamped))

                HStack {
                    Text(verbatim: formatTime(clamped))
                        .font(.system(size: isRegularLandscape ? 14 : 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.66))

                    Spacer()

                    if let stage = session.playerStatus.loadingStage, !stage.isEmpty {
                        HStack(spacing: 6) {
                            ProgressView()
                                .scaleEffect(0.7)
                                .tint(OLEDTheme.amberWarn)
                            Text(stage)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(OLEDTheme.amberWarn)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(OLEDTheme.amberWarn.opacity(0.14), in: Capsule())

                        Spacer()
                    }

                    Text(verbatim: "-\(formatTime(max(0, duration - clamped)))")
                        .font(.system(size: isRegularLandscape ? 14 : 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.66))
                }
            }
        }
    }

    private func standbyControlsRow(compact: Bool) -> some View {
        let skipCircleSize: CGFloat = compact ? 44 : 60
        let skipIconSize: CGFloat = compact ? 20 : 23
        let playCircleSize: CGFloat = compact ? 54 : 74
        let playIconSize: CGFloat = compact ? 24 : 30
        let actionCircleSize: CGFloat = compact ? 36 : 44

        return HStack(spacing: compact ? 12 : 18) {
            // Left Primary Transport Group
            HStack(spacing: compact ? 14 : 22) {
                Button {
                    HapticsManager.transportAction()
                    Task { await session.previousTrack() }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: skipIconSize, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: skipCircleSize, height: skipCircleSize)
                        .background(Color.white.opacity(0.10), in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("player.prev", en: "Previous Track", ru: "Предыдущий трек"))

                Button {
                    HapticsManager.transportAction()
                    Task { await session.togglePlayPause() }
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white)
                            .frame(width: playCircleSize, height: playCircleSize)
                            .shadow(color: .black.opacity(0.35), radius: 12, y: 6)

                        if session.playerStatus.isBuffering == true {
                            Circle()
                                .trim(from: 0, to: 0.72)
                                .stroke(OLEDTheme.amberWarn, lineWidth: 2.5)
                                .frame(width: playCircleSize + 8, height: playCircleSize + 8)
                        }

                        Image(systemName: session.playerStatus.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: playIconSize, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: session.playerStatus.isPlaying ? 0 : 1.5)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    session.playerStatus.isPlaying
                        ? AMRLocalization.string("player.pause", en: "Pause", ru: "Пауза")
                        : AMRLocalization.string("player.play", en: "Play", ru: "Воспроизвести")
                )

                Button {
                    HapticsManager.transportAction()
                    Task { await session.nextTrack() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: skipIconSize, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: skipCircleSize, height: skipCircleSize)
                        .background(Color.white.opacity(0.10), in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("player.next", en: "Next Track", ru: "Следующий трек"))
            }

            Spacer(minLength: 8)

            // Right Action Group: Favorite on Compact Mobile Landscape; full actions on iPad / StandBy TV Mode
            HStack(spacing: compact ? 8 : 12) {
                if !compact {
                    roundActionButton(
                        icon: "shuffle",
                        size: actionCircleSize,
                        isActive: session.playerStatus.shuffle,
                        activeColor: OLEDTheme.crimsonLive,
                        accessibilityLabel: AMRLocalization.string("player.shuffle", en: "Shuffle", ru: "Перемешать")
                    ) {
                        HapticsManager.selection()
                        Task { await session.toggleShuffle() }
                    }
                    .disabled(session.playerStatus.isRadio)
                    .opacity(session.playerStatus.isRadio ? 0.35 : 1.0)

                    Button {
                        HapticsManager.selection()
                        Task { await session.cycleRepeat() }
                    } label: {
                        let isRepeatOn = session.playerStatus.repeatMode != "off"
                        let isRepeatOne = session.playerStatus.repeatMode == "one"
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "repeat")
                                .font(.system(size: compact ? 15 : 17, weight: .semibold))
                                .foregroundStyle(isRepeatOn ? .white : .white.opacity(0.76))
                                .frame(width: actionCircleSize, height: actionCircleSize)
                                .background(
                                    isRepeatOn ? OLEDTheme.crimsonLive.opacity(0.28) : Color.white.opacity(0.08),
                                    in: Circle()
                                )
                                .overlay(
                                    Circle().stroke(
                                        isRepeatOn ? OLEDTheme.crimsonLive.opacity(0.58) : Color.white.opacity(0.14),
                                        lineWidth: 1
                                    )
                                )

                            if isRepeatOne {
                                Text(verbatim: "1")
                                    .font(.system(size: 9, weight: .heavy))
                                    .foregroundStyle(Color(red: 11 / 255, green: 11 / 255, blue: 14 / 255))
                                    .frame(width: 15, height: 15)
                                    .background(Color.white, in: Circle())
                                    .offset(x: 2, y: -2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AMRLocalization.string("player.repeat", en: "Repeat", ru: "Повтор"))
                }

                roundActionButton(
                    icon: (session.playerStatus.track?.favorited ?? false) ? "star.fill" : "star",
                    size: actionCircleSize,
                    isActive: session.playerStatus.track?.favorited ?? false,
                    activeColor: .white,
                    useCrimsonFillWhenActive: false,
                    accessibilityLabel: AMRLocalization.string("player.favorite", en: "Favorite", ru: "В избранное")
                ) {
                    HapticsManager.tap()
                    Task { await session.toggleFavorite() }
                }
                .disabled(session.playerStatus.track == nil)
                .opacity(session.playerStatus.track == nil ? 0.35 : 1.0)

                if !compact {
                    if session.isAICuratorEnabled, let track = session.playerStatus.track {
                        Button {
                            HapticsManager.transportAction()
                            triggerAITrackVibe(from: track)
                        } label: {
                            ZStack {
                                if isCuratingVibe {
                                    ProgressView()
                                        .scaleEffect(0.72)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: compact ? 15 : 17, weight: .semibold))
                                        .foregroundStyle(OLEDTheme.violetDSP)
                                }
                            }
                            .frame(width: actionCircleSize, height: actionCircleSize)
                            .background(OLEDTheme.violetDSP.opacity(0.16), in: Circle())
                            .overlay(Circle().stroke(OLEDTheme.violetDSP.opacity(0.40), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(isCuratingVibe)
                        .accessibilityLabel(AMRLocalization.string("tv.ai_track_vibe", en: "AI Track Vibe Mix", ru: "ИИ-подбор по треку"))
                    }

                    if session.hasCurrentTrackBooklet {
                        Button {
                            HapticsManager.tap()
                            openTrackBooklet()
                        } label: {
                            ZStack {
                                if isLoadingBooklet {
                                    ProgressView()
                                        .scaleEffect(0.72)
                                        .tint(OLEDTheme.crimsonLive)
                                } else {
                                    Image(systemName: "book.pages")
                                        .font(.system(size: compact ? 15 : 17, weight: .semibold))
                                        .foregroundStyle(OLEDTheme.crimsonLive)
                                }
                            }
                            .frame(width: actionCircleSize, height: actionCircleSize)
                            .background(OLEDTheme.crimsonLive.opacity(0.18), in: Circle())
                            .overlay(Circle().stroke(OLEDTheme.crimsonLive.opacity(0.45), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoadingBooklet)
                        .accessibilityLabel(AMRLocalization.string("booklet.digital", en: "Digital Booklet", ru: "Цифровой буклет"))
                    }
                }
            }
        }
    }

    private func roundActionButton(
        icon: String,
        size: CGFloat,
        isActive: Bool,
        activeColor: Color,
        useCrimsonFillWhenActive: Bool = true,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size < 40 ? 15 : 17, weight: .semibold))
                .foregroundStyle(isActive ? activeColor : .white.opacity(0.76))
                .frame(width: size, height: size)
                .background(
                    isActive
                        ? (useCrimsonFillWhenActive ? OLEDTheme.crimsonLive.opacity(0.26) : Color.white.opacity(0.16))
                        : Color.white.opacity(0.08),
                    in: Circle()
                )
                .overlay(
                    Circle().stroke(
                        isActive
                            ? (useCrimsonFillWhenActive ? OLEDTheme.crimsonLive.opacity(0.58) : Color.white.opacity(0.32))
                            : Color.white.opacity(0.14),
                        lineWidth: 1
                    )
                )
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func standbyVolumeBar(compact: Bool) -> some View {
        let maxVol = Double(max(1, session.playerStatus.effectiveMaxVolume))
        let displayVol = isDraggingVolume ? localVolumeDraft : Double(session.playerStatus.effectiveVolume)
        let isExtAmp = session.playerStatus.isExternalAmpActive
        let isInteractive = session.isExternalAmpVolumeInteractive
        let isMuted = session.playerStatus.ampMuted == true || (!isExtAmp && displayVol <= 0.5)
        let progress = CGFloat(min(1, max(0, displayVol / maxVol)))
        let restTrackHeight: CGFloat = compact ? 6 : 7
        let activeTrackHeight: CGFloat = compact ? 9 : 11
        let trackHeight: CGFloat = isDraggingVolume ? activeTrackHeight : restTrackHeight
        let crimsonAccent = Color(red: 1.0, green: 69 / 255, blue: 58 / 255)
        let levelText = "\(Int(displayVol.rounded()))%"

        return HStack(spacing: compact ? 4 : 8) {
            HStack(spacing: compact ? 4 : 8) {
                Button {
                    HapticsManager.tap()
                    Task { await session.toggleMute() }
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : (displayVol > maxVol * 0.5 ? "speaker.wave.2.fill" : "speaker.wave.1.fill"))
                        .font(.system(size: compact ? 15 : 17, weight: .semibold))
                        .foregroundStyle(isMuted ? crimsonAccent : .white.opacity(0.76))
                        .frame(minWidth: 38, minHeight: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isInteractive)
                .accessibilityLabel(
                    isMuted
                        ? AMRLocalization.string("volume.unmute_a11y", en: "Unmute", ru: "Включить звук")
                        : AMRLocalization.string("volume.mute_a11y", en: "Mute", ru: "Выключить звук")
                )

                Button {
                    HapticsManager.selection()
                    Task { await session.stepVolume(by: -1) }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: compact ? 11 : 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(width: compact ? 26 : 30, height: compact ? 26 : 30)
                        .background(Color.white.opacity(0.10), in: Circle())
                        .frame(minWidth: 38, minHeight: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isInteractive)
                .accessibilityLabel(AMRLocalization.string("volume.step_down", en: "Volume -1%", ru: "Громкость -1%"))

                GeometryReader { barGeo in
                    let width = max(1, barGeo.size.width)
                    let filledWidth = max(0, min(width, width * progress))

                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.14))
                            .frame(height: trackHeight)

                        Capsule(style: .continuous)
                            .fill(
                                isDraggingVolume
                                    ? AnyShapeStyle(LinearGradient(
                                        colors: [.white.opacity(0.92), crimsonAccent],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ))
                                    : AnyShapeStyle(Color.white.opacity(0.85))
                            )
                            .frame(width: filledWidth, height: trackHeight)

                        Circle()
                            .fill(Color.white)
                            .frame(width: 12, height: 12)
                            .shadow(color: .black.opacity(0.45), radius: 4, y: 1.5)
                            .offset(x: max(0, min(width - 12, filledWidth - 6)))
                            .scaleEffect(isDraggingVolume ? 1.0 : 0.001)
                            .opacity(isDraggingVolume ? 1 : 0)

                        if isDraggingVolume {
                            Text(verbatim: "\(Int(displayVol.rounded()))%")
                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.78), in: Capsule())
                                .overlay(
                                    Capsule()
                                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                                .fixedSize()
                                .position(x: max(24, min(width - 24, filledWidth)), y: compact ? -10 : -14)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(height: compact ? 30 : 34)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($isVolumeTouchActive) { _, state, _ in
                                state = true
                            }
                            .onChanged { value in
                                guard isInteractive else { return }
                                if !isDraggingVolume {
                                    HapticsManager.tap()
                                }
                                isDraggingVolume = true
                                let ratio = min(1, max(0, Double(value.location.x / width)))
                                let targetVol = (ratio * maxVol).rounded()
                                localVolumeDraft = targetVol
                                session.setVolumeLive(targetVol)
                            }
                            .onEnded { value in
                                guard isInteractive else {
                                    isDraggingVolume = false
                                    return
                                }
                                let ratio = min(1, max(0, Double(value.location.x / width)))
                                let finalVol = (ratio * maxVol).rounded()
                                localVolumeDraft = finalVol
                                isDraggingVolume = false
                                Task { await session.setVolume(finalVol) }
                            }
                    )
                    .onChange(of: isVolumeTouchActive) { wasActive, nowActive in
                        if wasActive && !nowActive && isDraggingVolume {
                            isDraggingVolume = false
                        }
                    }
                }
                .frame(height: compact ? 30 : 34)
                .allowsHitTesting(isInteractive)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(AMRLocalization.string("player.volume", en: "Volume", ru: "Громкость"))
                .accessibilityValue(levelText)
                .accessibilityAdjustableAction { direction in
                    guard isInteractive else { return }
                    let step: Double = 5
                    let nextVol: Double
                    switch direction {
                    case .increment:
                        nextVol = min(maxVol, displayVol + step)
                    case .decrement:
                        nextVol = max(0, displayVol - step)
                    @unknown default:
                        return
                    }
                    localVolumeDraft = nextVol
                    Task { await session.setVolume(nextVol) }
                }

                Button {
                    HapticsManager.selection()
                    Task { await session.stepVolume(by: 1) }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: compact ? 11 : 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(width: compact ? 26 : 30, height: compact ? 26 : 30)
                        .background(Color.white.opacity(0.10), in: Circle())
                        .frame(minWidth: 38, minHeight: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isInteractive)
                .accessibilityLabel(AMRLocalization.string("volume.step_up", en: "Volume +1%", ru: "Громкость +1%"))

                Text(verbatim: levelText)
                    .font(.system(size: compact ? 12 : 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: compact ? 38 : 44, alignment: .trailing)
            }
            .opacity(isInteractive ? 1.0 : 0.45)
        }
        .animation(.easeOut(duration: 0.16), value: isDraggingVolume)
    }

    // MARK: - Actions

    private func triggerAITrackVibe(from track: TrackInfo) {
        isCuratingVibe = true
        showTVToast(AMRLocalization.format("tv.ai_generating", en: "AI curating mix for %@...", ru: "ИИ подбирает микс к «%@»...", track.name))
        Task {
            defer { isCuratingVibe = false }
            _ = try? await session.curateAIFromTrack(track, autoPlay: true)
        }
    }

    private func openTrackBooklet() {
        if let current = session.currentTrackBooklet, current.isAvailable {
            presentedBooklet = current
            return
        }
        guard let track = session.playerStatus.track else { return }
        isLoadingBooklet = true
        Task {
            defer { isLoadingBooklet = false }
            if let booklet = await session.cachedOrFetchBooklet(
                albumId: track.extractedCatalogAlbumId,
                album: track.album,
                artist: track.artist,
                trackName: track.name
            ), booklet.isAvailable {
                presentedBooklet = booklet
            }
        }
    }

    private func showTVToast(_ message: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            tvToast = message
        }
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if tvToast == message {
                withAnimation(.easeIn(duration: 0.2)) {
                    tvToast = nil
                }
            }
        }
    }

    // MARK: - Full PWA Overlay Modals (Queue / Library / AI Mood Tag Cloud)

    @ViewBuilder
    private func drawerOverlay(_ drawer: StandByDrawer) -> some View {
        ZStack {
            Color(red: 6 / 255, green: 6 / 255, blue: 10 / 255).opacity(0.92)
                .background(.ultraThinMaterial.opacity(0.55))
                .ignoresSafeArea()

            VStack(spacing: 18) {
                drawerHeader(drawer)
                    .padding(.horizontal, isRegularLandscape ? 42 : 24)
                    .padding(.top, isRegularLandscape ? 26 : 18)

                ScrollViewReader { scrollProxy in
                    ScrollView(showsIndicators: false) {
                        switch drawer {
                        case .queue:
                            standbyQueueModalBody(scrollProxy: scrollProxy)
                        case .library:
                            standbyLibraryModalBody
                        case .aiMood:
                            standbyAIMoodModalBody
                        }
                    }
                    .scrollDisabled(drawer == .queue && isReorderingTVQueue)
                }
                .padding(.bottom, 28)
            }
        }
    }

    private func drawerHeader(_ drawer: StandByDrawer) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                if drawer == .aiMood {
                    Text(verbatim: "APPLE NEURAL ENGINE")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(OLEDTheme.violetDSP)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(OLEDTheme.violetDSP.opacity(0.16), in: Capsule())
                }

                Text(drawerTitle(drawer))
                    .font(.system(size: isRegularLandscape ? 30 : 22, weight: .bold))
                    .foregroundStyle(.white)

                Text(drawerSubtitle(drawer))
                    .font(.system(size: isRegularLandscape ? 15 : 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.56))
            }

            Spacer()

            HStack(spacing: 10) {
                if drawer == .queue {
                    Button {
                        HapticsManager.transportAction()
                        Task { await session.toggleStopAfterCurrent() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: session.stopAfterCurrent ? "stop.circle.fill" : "stop.circle")
                                .font(.system(size: 13, weight: .semibold))
                            Text(AMRLocalization.string("queue.stop_after_short", en: "Stop After", ru: "После трека"))
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(session.stopAfterCurrent ? OLEDTheme.amberWarn : .white)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(session.stopAfterCurrent ? OLEDTheme.amberWarn.opacity(0.18) : Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().stroke(session.stopAfterCurrent ? OLEDTheme.amberWarn.opacity(0.45) : Color.white.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if drawer == .queue && upcomingQueueCount > 0 {
                    Button {
                        HapticsManager.tap()
                        Task {
                            await session.clearQueue()
                            showTVToast(AMRLocalization.string("queue.cleared", en: "Upcoming queue cleared", ru: "Очередь очищена"))
                        }
                    } label: {
                        Text(AMRLocalization.string("queue.clear_upcoming", en: "Clear", ru: "Очистить"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 38)
                            .background(Color.white.opacity(0.08), in: Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if drawer == .library && (session.isDemoMode || (session.deviceAuth?.allowLibraryModification ?? true)) {
                    Button {
                        HapticsManager.tap()
                        showTVLibraryConfigSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 13, weight: .semibold))
                            Text(AMRLocalization.string("tv.configure_tiles", en: "Configure", ru: "Настроить"))
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if drawer == .aiMood {
                    Button {
                        HapticsManager.tap()
                        withAnimation(.easeInOut(duration: 0.2)) {
                            aiPoolRotation += 1
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.trianglehead.2.clockwise")
                                .font(.system(size: 13, weight: .semibold))
                            Text(AMRLocalization.string("ai.more_variants", en: "More ideas", ru: "Другие варианты"))
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(OLEDTheme.violetDSP.opacity(0.22), in: Capsule())
                        .overlay(Capsule().stroke(OLEDTheme.violetDSP.opacity(0.45), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                standbyCircleButton(
                    icon: "xmark",
                    size: 42,
                    accessibilityLabel: AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")
                ) {
                    withAnimation(.easeOut(duration: 0.2)) { activeDrawer = nil }
                }
            }
        }
        .frame(maxWidth: 1480)
    }

    // MARK: - Queue Modal (History / Current / Up Next)

    private func standbyQueueModalBody(scrollProxy: ScrollViewProxy) -> some View {
        let allHistory = Array(resolvedHistoryTracks.enumerated())
        let visibleHistoryRows: [(Int, TrackInfo)] = Array(allHistory.reversed())
        let currentTrack = resolvedCurrentTrack
        let upcomingRows = Array(resolvedUpcomingTracks.enumerated())
        let isEmptyQueue = allHistory.isEmpty && currentTrack == nil && upcomingRows.isEmpty

        return VStack(alignment: .leading, spacing: 26) {
            if isEmptyQueue {
                Text(AMRLocalization.string("queue.empty", en: "Playback queue is empty", ru: "Очередь воспроизведения пуста"))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.10), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    )
            } else {
                if !allHistory.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        tvQueueSectionHeader(
                            title: AMRLocalization.string("queue.previous", en: "PREVIOUS", ru: "РАНЕЕ"),
                            count: allHistory.count,
                            dotColor: .white.opacity(0.35),
                            isCurrentSection: false
                        )

                        VStack(spacing: 8) {
                            ForEach(visibleHistoryRows, id: \.0) { historyIdx, track in
                                standbyQueueRow(
                                    displayNumber: nil,
                                    upcomingIndex: nil,
                                    track: track,
                                    role: .history,
                                    isDragged: false,
                                    dragHandle: nil
                                ) {
                                    Task { await session.playHistoryIndex(historyIdx) }
                                }
                            }
                        }
                    }
                }

                if let currentTrack {
                    VStack(alignment: .leading, spacing: 10) {
                        tvQueueSectionHeader(
                            title: AMRLocalization.string("queue.now_playing", en: "NOW PLAYING", ru: "СЕЙЧАС ИГРАЕТ"),
                            count: nil,
                            dotColor: OLEDTheme.crimsonLive,
                            isCurrentSection: true
                        )
                        standbyQueueRow(
                            displayNumber: nil,
                            upcomingIndex: nil,
                            track: currentTrack,
                            role: .current,
                            isDragged: false,
                            dragHandle: nil
                        ) {}
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    tvQueueSectionHeader(
                        title: AMRLocalization.string("queue.up_next", en: "UP NEXT", ru: "ДАЛЕЕ В ОЧЕРЕДИ"),
                        count: upcomingRows.count,
                        dotColor: .white.opacity(0.75),
                        isCurrentSection: false
                    )

                    if upcomingRows.isEmpty {
                        Text(AMRLocalization.string("queue.end", en: "End of queue", ru: "Конец очереди"))
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.46))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                            .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else {
                        let storeOffset = upcomingOffsetInStore
                        AMRReorderableUpcomingStack(
                            tracks: resolvedUpcomingTracks,
                            spacing: 8,
                            coordinateSpaceName: "amrStandByQueueReorderSpace",
                            scrollProxy: scrollProxy,
                            isReordering: $isReorderingTVQueue,
                            onDragActiveChanged: { active in
                                session.setQueueDragActive(active)
                            },
                            onMove: { fromIdx, toIdx in
                                session.commitQueueMoveOptimistically(from: fromIdx + storeOffset, to: toIdx + storeOffset)
                            }
                        ) { upcomingIdx, track, isDragged, gripHandle in
                            standbyQueueRow(
                                displayNumber: upcomingIdx + 1,
                                upcomingIndex: upcomingIdx,
                                storeIndex: upcomingIdx + storeOffset,
                                track: track,
                                role: .upcoming,
                                isDragged: isDragged,
                                dragHandle: gripHandle
                            ) {
                                guard !isReorderingTVQueue else { return }
                                Task { await session.playQueueIndex(upcomingIdx + storeOffset) }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 1480)
        .padding(.horizontal, isRegularLandscape ? 42 : 24)
    }

    private func tvQueueSectionHeader(title: String, count: Int?, dotColor: Color, isCurrentSection: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
                .shadow(color: isCurrentSection ? OLEDTheme.crimsonLive.opacity(0.85) : .clear, radius: 6)

            Text(title)
                .font(.system(size: 13, weight: .heavy))
                .tracking(1.4)
                .foregroundStyle(isCurrentSection ? Color(red: 1, green: 77 / 255, blue: 103 / 255) : .white.opacity(0.58))

            if let count {
                Text(verbatim: "\(count)")
                    .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 8)
                    .frame(minWidth: 22)
                    .frame(height: 20)
                    .background(Color.white.opacity(0.09), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
            }
        }
        .padding(.horizontal, 4)
    }

    private func standbyQueueRow(
        displayNumber: Int?,
        upcomingIndex: Int?,
        storeIndex: Int? = nil,
        track: TrackInfo,
        role: QueueRowRole,
        isDragged: Bool,
        dragHandle: AnyView?,
        onTap: @escaping () -> Void
    ) -> some View {
        let isCurrent = role == .current
        let coverSide: CGFloat = isCurrent ? (isRegularLandscape ? 78 : 60) : (isRegularLandscape ? 58 : 48)
        let effectiveStoreIndex = storeIndex ?? upcomingIndex

        return HStack(spacing: isRegularLandscape ? 18 : 12) {
            Button {
                guard !isCurrent else { return }
                HapticsManager.transportAction()
                onTap()
            } label: {
                HStack(spacing: isRegularLandscape ? 18 : 12) {
                    if isCurrent {
                        TVEqualizerBars(isPlaying: session.playerStatus.isPlaying)
                            .frame(width: 34)
                    } else if let displayNumber {
                        Text(verbatim: String(format: "%02d", displayNumber))
                            .font(.system(size: isRegularLandscape ? 15 : 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.45))
                            .frame(width: 34)
                    } else {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: isRegularLandscape ? 14 : 12.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.42))
                            .frame(width: 34)
                    }

                    ArtworkImageView(
                        artworkPath: track.resolvedArtworkPath,
                        transport: session.currentTransport,
                        cornerRadius: isCurrent ? 14 : 11,
                        trackSignature: track.canonicalTrackSignature
                    )
                    .frame(width: coverSide, height: coverSide)
                    .shadow(color: .black.opacity(isCurrent ? 0.6 : 0.4), radius: isCurrent ? 16 : 10, y: 4)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.name)
                            .font(.system(size: isCurrent ? (isRegularLandscape ? 22 : 17) : (isRegularLandscape ? 18 : 15), weight: isCurrent ? .bold : .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " • "))
                            .font(.system(size: isCurrent ? (isRegularLandscape ? 16 : 13) : (isRegularLandscape ? 14.5 : 12.5), weight: .medium))
                            .foregroundStyle(.white.opacity(isCurrent ? 0.80 : 0.58))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 10)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isCurrent)

            HStack(spacing: 10) {
                if isCurrent && session.stopAfterCurrent {
                    Button {
                        HapticsManager.tap()
                        Task { await session.toggleStopAfterCurrent(false) }
                    } label: {
                        Text(AMRLocalization.string("queue.stop_after_badge", en: "⏸ STOP AFTER", ru: "⏸ ПОСЛЕ ТРЕКА"))
                            .font(.system(size: 10.5, weight: .heavy))
                            .tracking(0.6)
                            .foregroundStyle(OLEDTheme.amberWarn)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(OLEDTheme.amberWarn.opacity(0.18), in: Capsule())
                            .overlay(Capsule().stroke(OLEDTheme.amberWarn.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if isCurrent {
                    Text(
                        session.playerStatus.isPlaying
                            ? AMRLocalization.string("tv.queue.playing", en: "PLAYING", ru: "ИГРАЕТ")
                            : AMRLocalization.string("tv.queue.paused", en: "PAUSED", ru: "ПАУЗА")
                    )
                        .font(.system(size: 11, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(session.playerStatus.isPlaying ? Color(red: 1, green: 105 / 255, blue: 126 / 255) : .white.opacity(0.75))
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(
                            (session.playerStatus.isPlaying ? OLEDTheme.crimsonLive : Color.white).opacity(0.18),
                            in: Capsule()
                        )
                }

                if role == .upcoming, let upcomingIndex, let effectiveStoreIndex {
                    if upcomingIndex > 0 {
                        Button {
                            HapticsManager.selection()
                            Task { await session.moveQueueTrack(from: effectiveStoreIndex, to: effectiveStoreIndex - 1) }
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white.opacity(0.78))
                                .frame(width: 28, height: 28)
                                .background(Color.white.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        HapticsManager.tap()
                        Task { await session.removeQueueIndex(effectiveStoreIndex) }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white.opacity(0.66))
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Text(track.formattedDuration)
                    .font(.system(size: isCurrent ? 17 : 15, weight: isCurrent ? .bold : .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(isCurrent ? 0.92 : 0.58))
                    .frame(minWidth: 46, alignment: .trailing)

                if let dragHandle {
                    dragHandle
                }
            }
        }
        .padding(.horizontal, isRegularLandscape ? 20 : 14)
        .padding(.vertical, isCurrent ? (isRegularLandscape ? 16 : 12) : (isRegularLandscape ? 12 : 9))
        .background(queueRowBackground(role: role), in: RoundedRectangle(cornerRadius: isCurrent ? 20 : 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: isCurrent ? 20 : 16, style: .continuous)
                .stroke(
                    isDragged
                        ? OLEDTheme.cyanICE.opacity(0.75)
                        : (isCurrent ? OLEDTheme.crimsonLive.opacity(0.58) : Color.white.opacity(role == .history ? 0.05 : 0.08)),
                    lineWidth: (isDragged || isCurrent) ? 1.5 : 1
                )
        )
        .opacity(role == .history ? 0.72 : 1.0)
    }

    private func queueRowBackground(role: QueueRowRole) -> LinearGradient {
        switch role {
        case .current:
            return LinearGradient(
                colors: [OLEDTheme.crimsonLive.opacity(0.22), Color.white.opacity(0.08), Color.white.opacity(0.04)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .history:
            return LinearGradient(
                colors: [Color.white.opacity(0.025)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .upcoming:
            return LinearGradient(
                colors: [Color.white.opacity(0.045)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    // MARK: - Library & Stations Poster Tile Grid

    private var standbyLibraryModalBody: some View {
        let tvCfg = session.tvLibraryConfig
        let filteredStations = session.stations.filter { st in
            let lowId = st.id.lowercased()
            let lowName = st.name.lowercased()
            if !tvCfg.showMyStation && (lowId.contains("personal") || lowName.contains("my station") || lowName.contains("моя станция")) {
                return false
            }
            if !tvCfg.showDiscoveryStation && (lowId.contains("discovery") || lowName.contains("discovery") || lowName.contains("открытий")) {
                return false
            }
            return true
        }
        let selectedPlaylistSet = Set(tvCfg.selectedPlaylistNames.map { $0.lowercased() })
        let filteredPlaylists: [PlaylistInfo] = {
            let base = session.playlists.filter { pl in
                Self.isVisibleStandbyPlaylistName(pl.name)
            }
            switch tvCfg.playlistsMode.lowercased() {
            case "none":
                return []
            case "selected":
                return base.filter { selectedPlaylistSet.contains($0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }
            default:
                return base
            }
        }()
        let personalMixes: [PlaylistInfo] = (session.exploreFeed?.personalMixes ?? []).filter { mix in
            let low = mix.name.lowercased()
            if !tvCfg.showFavoritesMix && (low.contains("favorites") || low.contains("вкусе")) { return false }
            if !tvCfg.showHeavyRotation && (low.contains("heavy rotation") || low.contains("повторе")) { return false }
            return true
        }
        let filteredAlbums: [AlbumInfo] = {
            switch tvCfg.albumsMode.lowercased() {
            case "none":
                return []
            case "selected":
                let selectedKeys = Set(tvCfg.selectedAlbums.map {
                    $0.key.isEmpty ? TVLibraryAlbumSelection.makeSelectionKey(name: $0.name, artist: $0.artist) : $0.key
                })
                let pool = session.albums.isEmpty ? session.recentAlbums : session.albums
                return pool.filter {
                    selectedKeys.contains(TVLibraryAlbumSelection.makeSelectionKey(name: $0.name, artist: $0.artist))
                }
            default:
                return session.recentAlbums.isEmpty ? session.albums : session.recentAlbums
            }
        }()
        let activeQueueName = session.queue.playlist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: isRegularLandscape ? 190 : 145, maximum: 245), spacing: isRegularLandscape ? 22 : 14)],
            spacing: isRegularLandscape ? 22 : 14
        ) {
            ForEach(filteredStations) { station in
                standbyPosterTile(
                    title: station.name,
                    subtitle: station.subtitle.isEmpty
                        ? AMRLocalization.string("tv.station.subtitle", en: "Radio Station", ru: "Радиостанция")
                        : station.subtitle,
                    artwork: station.artwork,
                    isActive: !activeQueueName.isEmpty && activeQueueName == station.name.lowercased()
                ) {
                    Task {
                        await session.playStation(station)
                        activeDrawer = nil
                    }
                }
            }

            ForEach(personalMixes, id: \.stableId) { mix in
                standbyPosterTile(
                    title: mix.name,
                    subtitle: mix.curatorName ?? AMRLocalization.string("tv.mix.personal", en: "Personal Mix", ru: "Персональный микс"),
                    artwork: mix.artworkUrl,
                    isActive: !activeQueueName.isEmpty && activeQueueName == mix.name.lowercased()
                ) {
                    Task {
                        await session.playPlaylist(mix)
                        activeDrawer = nil
                    }
                }
            }

            ForEach(filteredPlaylists, id: \.stableId) { playlist in
                standbyPosterTile(
                    title: playlist.name,
                    subtitle: AMRLocalization.tracksCount(playlist.trackCount),
                    artwork: playlist.artworkUrl,
                    isActive: !activeQueueName.isEmpty && activeQueueName == playlist.name.lowercased()
                ) {
                    Task {
                        await session.playPlaylist(playlist)
                        activeDrawer = nil
                    }
                }
            }

            ForEach(filteredAlbums, id: \.stableId) { album in
                standbyPosterTile(
                    title: album.name,
                    subtitle: album.artist,
                    artwork: album.artwork,
                    isActive: session.playerStatus.track?.album.lowercased() == album.name.lowercased()
                ) {
                    Task {
                        await session.playAlbum(album)
                        activeDrawer = nil
                    }
                }
            }
        }
        .frame(maxWidth: 1480)
        .padding(.horizontal, isRegularLandscape ? 42 : 24)
    }

    private func standbyPosterTile(
        title: String,
        subtitle: String,
        artwork: String?,
        isActive: Bool,
        onTap: @escaping () -> Void
    ) -> some View {
        Button {
            HapticsManager.transportAction()
            onTap()
        } label: {
            let plaque = AMRAnimatedPlaqueSpec.match(
                title: title,
                subtitle: subtitle,
                artwork: artwork ?? "",
                itemType: subtitle.lowercased().contains("station") || subtitle.lowercased().contains("станц") ? "station" : ""
            )
            ZStack(alignment: .bottomLeading) {
                PlaqueOrArtworkView(
                    spec: plaque,
                    artworkPath: artwork,
                    transport: session.currentTransport,
                    cornerRadius: 22,
                    showTypographyOnPlaque: false
                )
                .aspectRatio(1, contentMode: .fit)

                LinearGradient(
                    colors: [Color.black.opacity(0.05), Color.black.opacity(0.22), Color.black.opacity(0.90)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack {
                    HStack {
                        Spacer()
                        Image(systemName: isActive ? "waveform" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(
                                isActive ? OLEDTheme.crimsonLive : Color.black.opacity(0.55),
                                in: Circle()
                            )
                            .overlay(Circle().stroke(Color.white.opacity(0.20), lineWidth: 1))
                            .padding(12)
                    }
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: isRegularLandscape ? 16.5 : 14, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(subtitle)
                        .font(.system(size: isRegularLandscape ? 13 : 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.70))
                        .lineLimit(1)
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(isActive ? OLEDTheme.crimsonLive : Color.white.opacity(0.14), lineWidth: isActive ? 2.5 : 1)
            )
            .shadow(color: isActive ? OLEDTheme.crimsonLive.opacity(0.35) : .black.opacity(0.55), radius: 18, y: 8)
        }
        .buttonStyle(.plain)
    }

    // MARK: - AI Mood Tag Cloud

    private var standbyAIMoodModalBody: some View {
        let tags = buildStandbyAITags()
        let themeColors: [Color] = [
            Color(red: 191 / 255, green: 90 / 255, blue: 242 / 255),
            Color(red: 94 / 255, green: 92 / 255, blue: 230 / 255),
            OLEDTheme.cyanICE,
            OLEDTheme.crimsonLive,
            OLEDTheme.amberWarn,
            OLEDTheme.emerald
        ]

        return WrappingPillsLayout(spacing: 14) {
            ForEach(Array(tags.enumerated()), id: \.offset) { idx, tag in
                let accent = themeColors[idx % themeColors.count]
                let lang = AMRLocalization.currentLanguageCode
                let titleText = tag.localizedLabel(languageCode: lang)
                let promptText = tag.localizedPrompt(languageCode: lang)
                let isPinned = tag.isPinned || (session.aiCuratorSettings?.pinned.contains(where: { $0.prompt == tag.prompt }) ?? false)

                HStack(spacing: 10) {
                    Button {
                        HapticsManager.transportAction()
                        Task {
                            activeDrawer = nil
                            showTVToast(titleText)
                            _ = try? await session.curateAI(
                                prompt: promptText,
                                autoPlay: true,
                                requestId: Int.random(in: 100...99999)
                            )
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 7) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(accent)
                                Text(titleText)
                                    .font(.system(size: isRegularLandscape ? 18 : 15, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                            }
                            if promptText.lowercased() != titleText.lowercased() {
                                Text(promptText)
                                    .font(.system(size: isRegularLandscape ? 13 : 12))
                                    .foregroundStyle(.white.opacity(0.60))
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    if session.isDemoMode || (session.deviceAuth?.allowLibraryModification ?? true) {
                        Button {
                            HapticsManager.tap()
                            Task { await session.togglePinAIPrompt(tag) }
                        } label: {
                            Image(systemName: isPinned ? "star.fill" : "star")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isPinned ? Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255) : .white.opacity(0.38))
                                .padding(6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(
                    isPinned ? accent.opacity(0.14) : Color.white.opacity(0.055),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(isPinned ? accent.opacity(0.55) : accent.opacity(0.24), lineWidth: 1)
                )
            }
        }
        .frame(maxWidth: 1480, alignment: .leading)
        .padding(.horizontal, isRegularLandscape ? 42 : 24)
        .padding(.vertical, 8)
    }

    private func buildStandbyAITags() -> [AIPromptItem] {
        var combined: [AIPromptItem] = []
        var seen = Set<String>()

        let appendUnique: ([AIPromptItem]) -> Void = { items in
            for item in items {
                let key = item.prompt.lowercased()
                if !seen.contains(key) {
                    seen.insert(key)
                    combined.append(item)
                }
            }
        }

        appendUnique(session.aiCuratorSettings?.pinned ?? [])
        let suggestions = session.aiCuratorSettings?.suggestions ?? []
        if !suggestions.isEmpty {
            let offset = aiPoolRotation % suggestions.count
            let rotated = Array(suggestions[offset...]) + Array(suggestions[..<offset])
            appendUnique(rotated)
        }

        let extraPool: [AIPromptItem] = [
            AIPromptItem(
                label: "🌙 Late-Night Tube Jazz",
                prompt: "Late-night acoustic jazz with warm upright bass and saxophone",
                labelRU: "🌙 Ночной джаз на лампе",
                promptRU: "Ночной акустический джаз, тёплый контрабас и саксофон",
                labelEN: "🌙 Late-Night Tube Jazz",
                promptEN: "Late-night acoustic jazz with warm upright bass and saxophone"
            ),
            AIPromptItem(
                label: "🎹 Neoclassical & Grand Piano",
                prompt: "Chamber neoclassical solo grand piano and strings in a concert hall",
                labelRU: "🎹 Неоклассика и рояль",
                promptRU: "Камерная неоклассика, сольный рояль и струнные в большом зале",
                labelEN: "🎹 Neoclassical & Grand Piano",
                promptEN: "Chamber neoclassical solo grand piano and strings in a concert hall"
            ),
            AIPromptItem(
                label: "⚡️ Dynamic Reference Rock",
                prompt: "Progressive rock with live acoustic drums and wide soundstage",
                labelRU: "⚡️ Эталонный динамический рок",
                promptRU: "Прогрессив-рок с живыми барабанами и широкой сценой",
                labelEN: "⚡️ Dynamic Reference Rock",
                promptEN: "Progressive rock with live acoustic drums and wide soundstage"
            ),
            AIPromptItem(
                label: "🎧 Electronic & Sub-Bass",
                prompt: "Atmospheric IDM and deep electronic groove for high-resolution systems",
                labelRU: "🎧 Электроника и суббас",
                promptRU: "Атмосферный IDM и глубокий электронный грув для систем высокой чёткости",
                labelEN: "🎧 Electronic & Sub-Bass",
                promptEN: "Atmospheric IDM and deep electronic groove for high-resolution systems"
            ),
            AIPromptItem(
                label: "🌧 Rainy Vinyl Evening",
                prompt: "Warm analog soul and downtempo vinyl sessions",
                labelRU: "🌧 Дождливый вечер с винилом",
                promptRU: "Соул, даунтемпо и аналоговое тёплое звучание",
                labelEN: "🌧 Rainy Vinyl Evening",
                promptEN: "Warm analog soul and downtempo vinyl sessions"
            ),
            AIPromptItem(
                label: "🎻 Uncompressed Vocals & Acoustic",
                prompt: "Intimate jazz vocals and nylon-string guitar with full dynamic range",
                labelRU: "🎻 Вокал и акустика",
                promptRU: "Интимный джазовый вокал и нейлоновая гитара без компрессии",
                labelEN: "🎻 Uncompressed Vocals & Acoustic",
                promptEN: "Intimate jazz vocals and nylon-string guitar with full dynamic range"
            )
        ]
        if !extraPool.isEmpty {
            let rot = aiPoolRotation % extraPool.count
            appendUnique(Array(extraPool[rot...]) + Array(extraPool[..<rot]))
        }
        return combined
    }

    // MARK: - Helpers

    private func drawerTitle(_ drawer: StandByDrawer) -> String {
        switch drawer {
        case .queue: return AMRLocalization.string("queue.heading", en: "Playback Queue", ru: "Очередь воспроизведения")
        case .library: return AMRLocalization.string("tab.library_stations", en: "Library & Stations", ru: "Медиатека и станции")
        case .aiMood: return AMRLocalization.string("tv.ai.curator", en: "AI Mood Curator", ru: "ИИ-подбор по атмосфере")
        }
    }

    private func drawerSubtitle(_ drawer: StandByDrawer) -> String {
        switch drawer {
        case .queue:
            let qName = session.queue.playlist.isEmpty ? "AMR" : session.queue.playlist
            return "\(AMRLocalization.tracksCount(session.queue.tracks.count)) • \(qName)"
        case .library:
            return AMRLocalization.string("tv.library.sub", en: "Quick launch for stations, mixes, playlists & albums", ru: "Быстрый запуск станций, миксов, плейлистов и альбомов")
        case .aiMood:
            return AMRLocalization.string("tv.ai.sub", en: "Tap any mood vibe to start curated playback", ru: "Нажмите на вайб — музыка запустится сразу")
        }
    }

    private func standbyPillButton(icon: String, title: String?, action: @escaping () -> Void) -> some View {
        Button {
            HapticsManager.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                if let title {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, title == nil ? 11 : 14)
            .frame(height: 38)
            .background(Color(red: 26 / 255, green: 26 / 255, blue: 36 / 255).opacity(0.86), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func standbyCircleButton(
        icon: String,
        size: CGFloat = 38,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticsManager.tap()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.12), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct TVEqualizerBars: View {
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.14, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 3.5) {
                ForEach(0..<3, id: \.self) { idx in
                    let wave = isPlaying
                        ? 6 + 13 * abs(sin(t * (4.2 + Double(idx) * 1.1) + Double(idx) * 1.3))
                        : 6
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(OLEDTheme.crimsonLive)
                        .frame(width: 4, height: CGFloat(wave))
                }
            }
            .frame(height: 20, alignment: .bottom)
        }
    }
}

/// Interactive configurator for `set_tv_library_config` allowing the user to customize
/// which stations, personal mixes, playlists, and album shelves appear in StandBy / TV Mode.
private struct StandByLibraryConfigSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: AMRSessionStore

    @State private var draft: TVLibraryConfiguration

    init(session: AMRSessionStore) {
        self.session = session
        _draft = State(initialValue: session.tvLibraryConfig)
    }

    private var userPlaylists: [PlaylistInfo] {
        session.playlists.filter { pl in
            TVModeView.isVisibleStandbyPlaylistName(pl.name)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(AMRLocalization.string("tv.cfg.stations_mixes", en: "Stations & Personal Mixes", ru: "Станции и персональные миксы")) {
                    Toggle(AMRLocalization.string("plaque.personal_title", en: "My Station", ru: "Моя станция"), isOn: $draft.showMyStation)
                    Toggle(AMRLocalization.string("plaque.discovery_title", en: "Discovery Station", ru: "Станция открытий"), isOn: $draft.showDiscoveryStation)
                    Toggle(AMRLocalization.string("plaque.favorites_title", en: "Favorites Mix", ru: "В моём вкусе"), isOn: $draft.showFavoritesMix)
                    Toggle(AMRLocalization.string("plaque.heavy_title", en: "Heavy Rotation Mix", ru: "Сейчас на повторе"), isOn: $draft.showHeavyRotation)
                }

                Section(AMRLocalization.string("tab.playlists", en: "Playlists", ru: "Плейлисты")) {
                    Picker(AMRLocalization.string("tv.cfg.display", en: "Display", ru: "Отображение"), selection: $draft.playlistsMode) {
                        Text(AMRLocalization.string("tv.cfg.all", en: "All", ru: "Все")).tag("all")
                        Text(AMRLocalization.string("tv.cfg.selected", en: "Selected", ru: "Выбранные")).tag("selected")
                        Text(AMRLocalization.string("tv.cfg.hidden", en: "Hidden", ru: "Скрыть")).tag("none")
                    }

                    if draft.playlistsMode == "selected" {
                        ForEach(userPlaylists, id: \.stableId) { pl in
                            let isChosen = draft.selectedPlaylistNames.contains {
                                $0.caseInsensitiveCompare(pl.name) == .orderedSame
                            }
                            Button {
                                HapticsManager.selection()
                                if isChosen {
                                    draft.selectedPlaylistNames.removeAll {
                                        $0.caseInsensitiveCompare(pl.name) == .orderedSame
                                    }
                                } else {
                                    draft.selectedPlaylistNames.append(pl.name)
                                }
                            } label: {
                                HStack {
                                    Text(pl.name)
                                        .foregroundStyle(OLEDTheme.primaryText)
                                    Spacer()
                                    if isChosen {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(OLEDTheme.crimsonLive)
                                    }
                                }
                            }
                        }
                    }
                }

                Section(AMRLocalization.string("search.albums", en: "Albums", ru: "Альбомы")) {
                    Picker(AMRLocalization.string("tv.cfg.display", en: "Display", ru: "Отображение"), selection: $draft.albumsMode) {
                        Text(AMRLocalization.string("tv.cfg.recent_albums", en: "Recently Added", ru: "Недавние альбомы")).tag("recent")
                        Text(AMRLocalization.string("tv.cfg.selected_only", en: "Selected Only", ru: "Выбранные")).tag("selected")
                        Text(AMRLocalization.string("tv.cfg.hidden", en: "Hidden", ru: "Скрыть")).tag("none")
                    }
                    if draft.albumsMode == "selected" {
                        let albumPool = session.albums.isEmpty ? session.recentAlbums : session.albums
                        ForEach(albumPool, id: \.stableId) { alb in
                            let albKey = TVLibraryAlbumSelection.makeSelectionKey(name: alb.name, artist: alb.artist)
                            let isChosen = draft.selectedAlbums.contains {
                                ($0.key.isEmpty ? TVLibraryAlbumSelection.makeSelectionKey(name: $0.name, artist: $0.artist) : $0.key) == albKey
                            }
                            Button {
                                HapticsManager.selection()
                                if isChosen {
                                    draft.selectedAlbums.removeAll {
                                        ($0.key.isEmpty ? TVLibraryAlbumSelection.makeSelectionKey(name: $0.name, artist: $0.artist) : $0.key) == albKey
                                    }
                                } else {
                                    draft.selectedAlbums.append(
                                        TVLibraryAlbumSelection(key: albKey, id: alb.id, name: alb.name, artist: alb.artist)
                                    )
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(alb.name)
                                            .foregroundStyle(OLEDTheme.primaryText)
                                            .lineLimit(1)
                                        if !alb.artist.isEmpty {
                                            Text(alb.artist)
                                                .font(.caption)
                                                .foregroundStyle(OLEDTheme.secondaryText)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if isChosen {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(OLEDTheme.crimsonLive)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(AMRLocalization.string("tv.cfg.title", en: "StandBy Library", ru: "Плитки ТВ-режима"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AMRLocalization.string("common.save", en: "Save", ru: "Сохранить")) {
                        Task {
                            await session.updateTVLibraryConfiguration(draft)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .amrModalToastOverlay(session: session)
    }
}

private struct LiveStandbyRTABackdropView: View {
    let session: AMRSessionStore
    let isCompactMobileLandscape: Bool
    let isPaused: Bool

    var body: some View {
        VStack {
            Spacer()
            SpectralRTAView(
                levels: session.rtaLevels,
                sampleRateHz: session.playerStatus.sourceSampleRate ?? Int(session.playerStatus.audioDeviceSampleRate ?? 192000),
                isAuthenticHiRes: session.playerStatus.spectralAnalysis?.isAuthentic ?? true,
                isPlaying: session.playerStatus.isPlaying && !isPaused,
                style: .standbyBackdrop
            )
            .frame(height: isCompactMobileLandscape ? 110 : 195)
            .opacity(0.68)
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}
