import AMRKit
import QuartzCore
import SwiftUI
import UIKit

/// Strict pure-OLED AMR Now Playing deck matching `AMRMac/Web` (`#view-now-playing`) 1:1 in geometry,
/// typography, badge hierarchy, interactive artwork physics, and transport button sizes/colors.
public struct NowPlayingPaneView: View {
    @Environment(\.amrBottomDockInset) private var bottomDockInset
    @Environment(\.amrIsTabVisible) private var isTabVisible
    @Bindable var session: AMRSessionStore
    public var isModalSheet: Bool
    public var isDesktopSplit: Bool
    public var isMotionSuppressed: Bool
    public var onDismiss: (() -> Void)?
    public var onOpenTVMode: (() -> Void)?
    public var onNavigateToAlbum: ((AlbumInfo) -> Void)?
    public var onLaunchSonicBridge: ((String) -> Void)?
    public var onModalPresentationChange: ((Bool) -> Void)?

    #if DEBUG
    @State private var showSignalPath = false
    @State private var showSystemInfo = ProcessInfo.processInfo.arguments.contains("--open-system")
    #else
    @State private var showSignalPath = false
    @State private var showSystemInfo = false
    #endif
    @AppStorage("amr.client.showVolumeStepButtons") private var showVolumeStepButtons: Bool = false
    @State private var showTrackActions = false
    @State private var showSleepTimer = false
    @State private var showAlbumSheet = false
    @State private var resolvedAlbum: AlbumInfo?
    @State private var showArtistSheet = false
    @State private var resolvedArtist: ArtistInfo?
    @State private var isDraggingVolume = false
    @State private var localVolumeDraft: Double = 0
    @State private var artworkDragOffset: CGSize = .zero
    @State private var favPopTrigger: Int = 0

    public init(
        session: AMRSessionStore,
        isModalSheet: Bool = false,
        isDesktopSplit: Bool = false,
        isMotionSuppressed: Bool = false,
        onDismiss: (() -> Void)? = nil,
        onOpenTVMode: (() -> Void)? = nil,
        onNavigateToAlbum: ((AlbumInfo) -> Void)? = nil,
        onLaunchSonicBridge: ((String) -> Void)? = nil,
        onModalPresentationChange: ((Bool) -> Void)? = nil
    ) {
        self.session = session
        self.isModalSheet = isModalSheet
        self.isDesktopSplit = isDesktopSplit
        self.isMotionSuppressed = isMotionSuppressed
        self.onDismiss = onDismiss
        self.onOpenTVMode = onOpenTVMode
        self.onNavigateToAlbum = onNavigateToAlbum
        self.onLaunchSonicBridge = onLaunchSonicBridge
        self.onModalPresentationChange = onModalPresentationChange
    }

    private var isStreamLoading: Bool {
        session.playerStatus.isAmpWarmingUp
            || session.playerStatus.isStreamStalled == true
            || session.playerStatus.isBuffering == true
            || session.playerStatus.isStagingBuffer == true
    }

    private var isAnySheetPresented: Bool {
        showSignalPath || showSystemInfo || showTrackActions || showSleepTimer || showAlbumSheet || showArtistSheet
    }

    private var streamLoadingPillText: String? {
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
        if session.playerStatus.isStreamStalled == true {
            return AMRLocalization.string("player.cdn_waiting", en: "Waiting for Apple Music CDN…", ru: "Ожидание CDN Apple Music…")
        }
        if session.playerStatus.isBuffering == true || session.playerStatus.isStagingBuffer == true {
            return AMRLocalization.string("player.starting_cloud", en: "Starting Cloud Stream…", ru: "Запуск из облака…")
        }
        return nil
    }

    public var body: some View {
        let showsVolume = session.playerStatus.isVolumeControlAvailable
        let horizPad: CGFloat = isDesktopSplit ? 30 : 20
        let topPad: CGFloat = isModalSheet ? 4 : (isDesktopSplit ? 18 : 10)
        let extraDockClearance: CGFloat = (!isModalSheet && !isDesktopSplit && bottomDockInset > 0) ? bottomDockInset : 0

        return GeometryReader { geo in
            let containerWidth = max(240, geo.size.width - horizPad * 2)
            let metrics = PlayerVerticalMetrics(
                containerWidth: containerWidth,
                containerHeight: geo.size.height - extraDockClearance,
                isDesktopSplit: isDesktopSplit,
                isModalSheet: isModalSheet,
                showsVolume: showsVolume
            )
            let artworkSide = metrics.artworkSide
            let artRadius: CGFloat = 16
            let dragScale = max(0.92, 1.0 - abs(artworkDragOffset.width) / 1000.0 - max(0, artworkDragOffset.height) / 1200.0)

            ZStack {
                AmbientBackdropView(ambientRGB: session.ambientRGB, style: .playerGlow)

                VStack(spacing: 0) {
                    if isModalSheet {
                        Button {
                            HapticsManager.tap()
                            onDismiss?()
                        } label: {
                            Capsule()
                                .fill(Color.white.opacity(0.28))
                                .frame(width: 38, height: 5)
                                .frame(width: 96, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AMRLocalization.string("player.collapse", en: "Close Player", ru: "Свернуть плеер"))
                        .padding(.top, 4)
                        .padding(.bottom, 2)
                    }

                    headerBar

                    Spacer(minLength: 0)
                        .frame(maxHeight: metrics.headerToArt)

                    // 1:1 Square Artwork (`border-radius: 16px`, full container width when space allows)
                    ZStack {
                        ArtworkImageView(
                            artworkPath: session.playerStatus.track?.resolvedArtworkPath,
                            transport: session.currentTransport,
                            cornerRadius: artRadius,
                            fallbackSymbol: "hifispeaker.fill",
                            trackSignature: session.playerStatus.track?.canonicalTrackSignature
                        )

                        if isTabVisible,
                           !isMotionSuppressed,
                           !showSignalPath,
                           !showSystemInfo,
                           !showTrackActions,
                           !showAlbumSheet,
                           !showArtistSheet,
                           let motionURL = session.currentMotionArtworkURL {
                            MotionArtworkOverlayView(
                                videoURL: motionURL,
                                headers: session.currentMotionArtworkHeaders,
                                isPlaying: session.playerStatus.isPlaying,
                                cornerRadius: artRadius,
                                showBadge: false
                            )
                        }
                    }
                    .frame(width: artworkSide, height: artworkSide)
                    .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: artRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: artRadius, style: .continuous)
                            .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.80), radius: 24, y: 12)
                    .offset(
                        x: artworkDragOffset.width * 0.42,
                        y: max(0, artworkDragOffset.height) * 0.35
                    )
                    .scaleEffect(dragScale)
                    .gesture(
                        DragGesture(minimumDistance: 16)
                            .onChanged { value in
                                artworkDragOffset = value.translation
                            }
                            .onEnded { value in
                                let dx = value.translation.width
                                let dy = value.translation.height
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    artworkDragOffset = .zero
                                }
                                if abs(dx) > abs(dy) * 1.2 && abs(dx) > 52 {
                                    HapticsManager.transportAction()
                                    if dx < 0 {
                                        Task { await session.nextTrack() }
                                    } else {
                                        Task { await session.previousTrack() }
                                    }
                                } else if dy > 65 && abs(dx) < dy * 0.8, let onDismiss {
                                    HapticsManager.tap()
                                    onDismiss()
                                }
                            }
                    )

                    VStack(spacing: 0) {
                        trackMetadataRow
                            .padding(.bottom, metrics.metaToScrub)

                        pllScrubberSection
                            .padding(.bottom, metrics.scrubToTransport)

                        transportControlsRow

                        if showsVolume {
                            volumeControlSection
                                .padding(.top, metrics.transportToVolume)
                        }
                    }
                    .padding(.top, metrics.artToMeta)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, horizPad)
                .padding(.top, topPad)
                .padding(.bottom, metrics.bottomPad + extraDockClearance)
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .sheet(isPresented: $showSignalPath) {
            SignalPathSheetView(session: session)
                .pwaSignalPathSheetPresentation()
        }
        .sheet(isPresented: $showSystemInfo) {
            AMRSystemInfoSheet(session: session)
        }
        .sheet(isPresented: $showTrackActions) {
            if let track = session.playerStatus.track {
                TrackActionsSheetView(
                    session: session,
                    track: track,
                    onNavigateToAlbum: { album in
                        navigateToResolvedAlbum(album)
                    },
                    onLaunchSonicBridge: onLaunchSonicBridge
                )
                .environment(\.openInlineBooklet, nil)
            }
        }
        .sheet(isPresented: $showSleepTimer) {
            SleepTimerSheetView(session: session)
        }
        .sheet(isPresented: $showAlbumSheet) {
            if let resolvedAlbum {
                NavigationStack {
                    AlbumDetailView(
                        session: session,
                        album: resolvedAlbum,
                        onLaunchSonicBridge: { seed in
                            showAlbumSheet = false
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(360))
                                onLaunchSonicBridge?(seed)
                            }
                        }
                    )
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")) {
                                showAlbumSheet = false
                            }
                        }
                    }
                }
                .environment(\.openInlineBooklet, nil)
                .amrModalToastOverlay(session: session)
            }
        }
        .sheet(isPresented: $showArtistSheet) {
            if let resolvedArtist {
                NavigationStack {
                    ArtistDetailView(
                        session: session,
                        artist: resolvedArtist,
                        initialSource: "catalog",
                        onLaunchSonicBridge: { seed in
                            showArtistSheet = false
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(360))
                                onLaunchSonicBridge?(seed)
                            }
                        }
                    )
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")) {
                                showArtistSheet = false
                            }
                        }
                    }
                }
                .environment(\.openInlineBooklet, nil)
                .amrModalToastOverlay(session: session)
            }
        }
        .onAppear {
            onModalPresentationChange?(isAnySheetPresented)
        }
        .onChange(of: isAnySheetPresented) { _, presented in
            onModalPresentationChange?(presented)
        }
        .onChange(of: session.playerPresentationRequestToken) { _, _ in
            showTrackActions = false
            showAlbumSheet = false
            showArtistSheet = false
        }
    }

    // MARK: - Top Header (`header.player-top-header`)

    private var headerBar: some View {
        HStack(spacing: 6) {
            AMRBrandPillButton(session: session) {
                showSystemInfo = true
            }

            Spacer(minLength: 6)

            Button {
                HapticsManager.tap()
                showSignalPath = true
            } label: {
                let tierColor: Color = {
                    switch session.playerStatus.pwaQualityVerificationTier {
                    case .verified: return OLEDTheme.emerald
                    case .conversion: return Color(red: 192 / 255, green: 132 / 255, blue: 252 / 255)
                    case .warning: return OLEDTheme.amberWarn
                    case .degraded: return OLEDTheme.crimsonLive
                    case .unverified: return OLEDTheme.secondaryText
                    }
                }()
                let drScore = session.playerStatus.spectralAnalysis?.ttDrScore
                let drColor: Color = {
                    guard let dr = drScore else { return OLEDTheme.secondaryText }
                    return dr >= 12 ? OLEDTheme.emerald : (dr >= 8 ? Color(red: 1.0, green: 0.84, blue: 0.04) : OLEDTheme.crimsonLive)
                }()
                HStack(spacing: 5) {
                    Image(systemName: "play.circle")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(tierColor)
                        .shadow(color: tierColor.opacity(0.45), radius: 3)

                    Text(session.playerStatus.pwaQualityBadgeText)
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.45)
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    if let drScore {
                        Text(verbatim: "·")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(OLEDTheme.tertiaryText)
                        Text(verbatim: "DR\(drScore)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(drColor)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AMRLocalization.format("signal.open_a11y", en: "Signal Path: %@", ru: "Аудиотракт: %@", session.playerStatus.pwaQualityBadgeText))

            if !isDesktopSplit, (session.isDemoMode || (session.deviceAuth?.allowLibraryModification ?? true)), let wled = session.wledSettings, wled.enabled {
                WLEDModeMenuButton(
                    normalizedMode: wled.normalizedMode,
                    idleSleeping: wled.idleSleeping,
                    style: .playerCircle
                ) { chosenMode in
                    Task { await session.updateWLEDSettings(mode: chosenMode) }
                }
                .equatable()
            }

            if let onOpenTVMode {
                Button {
                    HapticsManager.tap()
                    onOpenTVMode()
                } label: {
                    Image(systemName: "tv")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(OLEDTheme.primaryText)
                        .frame(width: 32, height: 32)
                        .background(OLEDTheme.surfaceCard, in: Circle())
                        .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("tv.standby", en: "StandBy TV", ru: "ТВ-режим StandBy"))
            }
        }
    }

    // MARK: - Track Metadata Row (`div.track-meta`)

    private var trackMetadataRow: some View {
        let track = session.playerStatus.track
        let titleText = track?.name.isEmpty == false
            ? track!.name
            : AMRLocalization.string("player.not_playing", en: "Not Playing", ru: "Не исполняется")
        let artistText = track?.artist.isEmpty == false ? track!.artist : "Apple Music"
        let albumText = track?.album.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isFav = track?.favorited ?? false

        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                AMRPingPongMarqueeTitle(
                    text: titleText,
                    isActive: isTabVisible && !isAnySheetPresented && !isMotionSuppressed
                )

                let trimmedArtist = track?.artist.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let isNavigableArtist = !trimmedArtist.isEmpty && trimmedArtist.caseInsensitiveCompare("Apple Music") != .orderedSame
                Button {
                    guard let track, isNavigableArtist else { return }
                    HapticsManager.tap()
                    resolvedArtist = ArtistInfo(
                        name: trimmedArtist,
                        artwork: track.resolvedArtworkPath
                    )
                    showArtistSheet = true
                } label: {
                    Text(artistText)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .disabled(!isNavigableArtist)

                Button {
                    guard let track, !albumText.isEmpty else { return }
                    openCurrentTrackAlbum(track)
                } label: {
                    Text(albumText.isEmpty ? " " : albumText)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(OLEDTheme.tertiaryText)
                        .lineLimit(1)
                        .frame(minHeight: 18, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(albumText.isEmpty)

                if session.stopAfterCurrent || session.needsHiResBridgeDriver || session.sleepTimerMode.isActive {
                    WrappingPillsLayout(spacing: 6) {
                        if session.sleepTimerMode.isActive {
                            Button {
                                HapticsManager.tap()
                                showSleepTimer = true
                            } label: {
                                let labelText: String = {
                                    switch session.sleepTimerMode {
                                    case .countdown:
                                        let sec = max(0, session.sleepTimerRemainingSec ?? 0)
                                        return String(format: "%d:%02d", sec / 60, sec % 60)
                                    case .endOfTrack:
                                        return AMRLocalization.string("sleep.pill.track", en: "End of Track", ru: "После трека")
                                    case .endOfAlbum:
                                        return AMRLocalization.string("sleep.pill.album", en: "End of Album", ru: "После альбома")
                                    case .off:
                                        return ""
                                    }
                                }()
                                HStack(spacing: 4) {
                                    Image(systemName: "moon.zzz.fill")
                                        .font(.system(size: 10, weight: .bold))
                                    Text(verbatim: labelText)
                                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                        .lineLimit(1)
                                }
                                .foregroundStyle(OLEDTheme.amberWarn)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(OLEDTheme.amberWarn.opacity(0.14), in: Capsule())
                                .overlay(Capsule().stroke(OLEDTheme.amberWarn.opacity(0.35), lineWidth: 0.9))
                            }
                            .buttonStyle(.plain)
                        }

                        if session.stopAfterCurrent && session.sleepTimerMode != .endOfTrack {
                            Button {
                                HapticsManager.tap()
                                Task { await session.toggleStopAfterCurrent(false) }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "stop.circle.fill")
                                        .font(.system(size: 10, weight: .bold))
                                    Text(AMRLocalization.string("player.stop_after_pill", en: "Stop After Track", ru: "Стоп после трека"))
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(OLEDTheme.amberWarn)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(OLEDTheme.amberWarn.opacity(0.14), in: Capsule())
                                .overlay(Capsule().stroke(OLEDTheme.amberWarn.opacity(0.35), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }

                        if session.needsHiResBridgeDriver {
                            Button {
                                HapticsManager.tap()
                                showSignalPath = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 10, weight: .bold))
                                    Text(AMRLocalization.string("player.hires_bridge_pill", en: "Hi-Res Driver Needed", ru: "Нужен драйвер Hi-Res"))
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(OLEDTheme.amberWarn)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(OLEDTheme.amberWarn.opacity(0.14), in: Capsule())
                                .overlay(Capsule().stroke(OLEDTheme.amberWarn.opacity(0.35), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                // 1. Favorite 5-point Star (`40×40pt`, transparent bg, solid white when active)
                Button {
                    HapticsManager.tap()
                    favPopTrigger &+= 1
                    Task { await session.toggleFavorite() }
                } label: {
                    Image(systemName: isFav ? "star.fill" : "star")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(isFav ? Color.white : OLEDTheme.secondaryText)
                        .symbolEffect(.bounce, value: favPopTrigger)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(track == nil)
                .accessibilityLabel(AMRLocalization.string("player.favorite", en: "Favorite", ru: "В избранное"))

                // 2. More `•••` (`40×40pt`, `rgba(255,255,255,0.08)` circle + `#fa2d48` booklet dot)
                Button {
                    HapticsManager.tap()
                    showTrackActions = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.08), in: Circle())
                        .overlay(alignment: .topTrailing) {
                            if session.hasCurrentTrackBooklet {
                                Circle()
                                    .fill(Color(red: 250 / 255, green: 45 / 255, blue: 72 / 255))
                                    .frame(width: 7, height: 7)
                                    .shadow(color: Color(red: 250 / 255, green: 45 / 255, blue: 72 / 255).opacity(0.8), radius: 4)
                                    .offset(x: -7, y: 7)
                            }
                        }
                }
                .buttonStyle(.plain)
                .disabled(track == nil)
                .accessibilityLabel(AMRLocalization.string("track.actions.title", en: "Track Actions", ru: "Действия с треком"))
            }
        }
    }

    // MARK: - Scrubber (`div.scrubber-section`)

    private var pllScrubberSection: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !isTabVisible || isAnySheetPresented || isMotionSuppressed || !session.isSceneForeground || !session.playerStatus.isPlaying)) { context in
            let duration = max(1.0, session.scrubberClock.duration)
            let position = session.scrubberClock.position(at: context.date)
            let sliderBinding = Binding<Double>(
                get: { session.scrubberClock.position(at: Date()) },
                set: { newValue in
                    session.updateScrub(to: newValue)
                }
            )

            VStack(spacing: 2) {
                AMRSlimSlider(
                    value: sliderBinding,
                    in: 0...duration,
                    fillTint: .white,
                    trackTint: OLEDTheme.hairlineBorder,
                    thumbDiameter: 12.6,
                    activeThumbDiameter: 16.8,
                    isIndeterminateLoading: isStreamLoading,
                    onEditingChanged: { editing in
                        if editing {
                            session.beginScrub()
                        } else {
                            let target = session.scrubberClock.position(at: Date())
                            Task { await session.commitScrub(to: target) }
                        }
                    },
                    onEditingCancelled: {
                        session.cancelScrub()
                    }
                )
                .accessibilityLabel(AMRLocalization.string("player.scrubber", en: "Playback Position", ru: "Позиция воспроизведения"))
                .accessibilityValue(formatTime(position))

                HStack(spacing: 8) {
                    Text(verbatim: formatTime(position))
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(OLEDTheme.tertiaryText)

                    Spacer(minLength: 4)

                    if let loadingMsg = streamLoadingPillText {
                        let isWarmup = session.playerStatus.isAmpWarmingUp
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(isWarmup ? OLEDTheme.amberWarn : .white)
                            Text(loadingMsg)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(isWarmup ? OLEDTheme.amberWarn : .white.opacity(0.88))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 2)
                        .background((isWarmup ? OLEDTheme.amberWarn.opacity(0.14) : Color.white.opacity(0.08)), in: Capsule())
                        .overlay(Capsule().stroke((isWarmup ? OLEDTheme.amberWarn.opacity(0.38) : Color.white.opacity(0.14)), lineWidth: 1))

                        Spacer(minLength: 4)
                    }

                    if session.playerStatus.isRadio {
                        Text(AMRLocalization.string("badge.live", en: "LIVE", ru: "ЭФИР"))
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OLEDTheme.crimsonLive)
                    } else {
                        Text(verbatim: "-" + formatTime(max(0, duration - position)))
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                }
                .frame(minHeight: 20)
            }
        }
    }

    // MARK: - Transport Controls Row (`div.transport-controls`)

    private var transportControlsRow: some View {
        let isShuffle = session.playerStatus.shuffle
        let repeatMode = session.playerStatus.repeatMode
        let isRepeatActive = repeatMode != "off"

        return HStack(spacing: 0) {
            // 1. Shuffle (`44×44pt`, active `rgba(255,255,255,0.08)` + `#ffffff`)
            Button {
                HapticsManager.selection()
                Task { await session.toggleShuffle() }
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isShuffle ? Color.white : OLEDTheme.tertiaryText)
                    .frame(width: 44, height: 44)
                    .background(isShuffle ? Color.white.opacity(0.08) : Color.clear, in: Circle())
            }
            .buttonStyle(PWAScaleButtonStyle())
            .disabled(session.playerStatus.isRadio)
            .opacity(session.playerStatus.isRadio ? 0.34 : 1.0)
            .accessibilityLabel(AMRLocalization.string("player.shuffle", en: "Shuffle", ru: "Перемешать"))
            .accessibilityAddTraits(isShuffle ? .isSelected : [])

            Spacer(minLength: 0)

            // 2. Previous (`48×48pt`)
            Button {
                HapticsManager.transportAction()
                Task { await session.previousTrack() }
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
            }
            .buttonStyle(PWAScaleButtonStyle())
            .accessibilityLabel(AMRLocalization.string("player.prev", en: "Previous Track", ru: "Предыдущий трек"))

            Spacer(minLength: 0)

            // 3. Play / Pause (`64×64pt` solid `#ffffff` circle, `#000000` icon + outer buffering ring)
            Button {
                HapticsManager.transportAction()
                Task { await session.togglePlayPause() }
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 64, height: 64)
                        .shadow(color: Color.white.opacity(0.15), radius: 16, y: 4)

                    Image(systemName: session.playerStatus.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 25, weight: .bold))
                        .foregroundStyle(Color.black)
                        .offset(x: session.playerStatus.isPlaying ? 0 : 1.5)

                    if isStreamLoading {
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isTabVisible || isAnySheetPresented || isMotionSuppressed || !session.isSceneForeground)) { ctx in
                            let angle = (ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.85) / 0.85) * 360.0
                            Circle()
                                .trim(from: 0, to: 0.28)
                                .stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                .frame(width: 72, height: 72)
                                .rotationEffect(.degrees(angle))
                        }
                    }
                }
                .frame(width: 72, height: 72)
            }
            .buttonStyle(PWAScaleButtonStyle(pressedScale: 0.94))
            .accessibilityLabel(
                session.playerStatus.isPlaying
                    ? AMRLocalization.string("player.pause", en: "Pause", ru: "Пауза")
                    : AMRLocalization.string("player.play", en: "Play", ru: "Воспроизвести")
            )

            Spacer(minLength: 0)

            // 4. Next (`48×48pt`)
            Button {
                HapticsManager.transportAction()
                Task { await session.nextTrack() }
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
            }
            .buttonStyle(PWAScaleButtonStyle())
            .accessibilityLabel(AMRLocalization.string("player.next", en: "Next Track", ru: "Следующий трек"))

            Spacer(minLength: 0)

            // 5. Repeat (`44×44pt`, active `rgba(255,255,255,0.08)` + `#ffffff` + `"1"` badge)
            Button {
                HapticsManager.selection()
                Task { await session.cycleRepeat() }
            } label: {
                Image(systemName: "repeat")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isRepeatActive ? Color.white : OLEDTheme.tertiaryText)
                    .frame(width: 44, height: 44)
                    .background(isRepeatActive ? Color.white.opacity(0.08) : Color.clear, in: Circle())
                    .overlay(alignment: .topTrailing) {
                        if repeatMode == "one" {
                            Text(verbatim: "1")
                                .font(.system(size: 8.5, weight: .heavy))
                                .foregroundStyle(Color(red: 11 / 255, green: 11 / 255, blue: 14 / 255))
                                .frame(minWidth: 13, minHeight: 13)
                                .background(Color.white, in: Capsule())
                                .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                                .offset(x: -5, y: 6)
                        }
                    }
            }
            .buttonStyle(PWAScaleButtonStyle())
            .accessibilityLabel(AMRLocalization.string("player.repeat", en: "Repeat", ru: "Повтор"))
            .accessibilityAddTraits(isRepeatActive ? .isSelected : [])
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Volume Bar (`div#volume-section`)

    private var volumeControlSection: some View {
        let maxVol = max(10.0, Double(session.playerStatus.effectiveMaxVolume))
        let currentVol = Double(session.playerStatus.effectiveVolume)
        let activeVol = isDraggingVolume ? localVolumeDraft : min(maxVol, currentVol)
        let intVol = Int(activeVol.rounded())
        let isExtAmp = session.playerStatus.isExternalAmpActive
        let isInteractive = session.isExternalAmpVolumeInteractive
        let muted = (session.playerStatus.ampMuted ?? false) || (!isExtAmp && intVol == 0)

        let speakerSymbol: String = {
            if muted || intVol == 0 { return "speaker.slash.fill" }
            if intVol < 50 { return "speaker.wave.1.fill" }
            return "speaker.wave.2.fill"
        }()

        let levelLabel = "\(intVol)%"

        return HStack(spacing: 4) {
            HStack(spacing: 2) {
                Button {
                    HapticsManager.tap()
                    Task { await session.toggleMute() }
                } label: {
                    Image(systemName: speakerSymbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(muted ? OLEDTheme.amberWarn : OLEDTheme.secondaryText)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PWAScaleButtonStyle(pressedScale: 0.90))
                .disabled(!isInteractive)
                .accessibilityLabel(
                    muted
                        ? AMRLocalization.string("volume.unmute_a11y", en: "Unmute", ru: "Включить звук")
                        : AMRLocalization.string("volume.mute_a11y", en: "Mute", ru: "Выключить звук")
                )

                if showVolumeStepButtons {
                    Button {
                        HapticsManager.selection()
                        Task { await session.stepVolume(by: -1) }
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(OLEDTheme.primaryText)
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.08), in: Circle())
                            .frame(width: 38, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PWAScaleButtonStyle(pressedScale: 0.88))
                    .disabled(!isInteractive)
                    .accessibilityLabel(AMRLocalization.string("volume.step_down", en: "Volume -1%", ru: "Громкость -1%"))
                }

                AMRSlimSlider(
                    value: Binding(
                        get: { activeVol },
                        set: { newVal in
                            localVolumeDraft = newVal
                            session.setVolumeLive(newVal)
                        }
                    ),
                    in: 0...maxVol,
                    fillTint: Color.white,
                    trackTint: Color.white.opacity(0.15),
                    thumbDiameter: 14,
                    activeThumbDiameter: 16,
                    onEditingChanged: { editing in
                        isDraggingVolume = editing
                        if editing {
                            localVolumeDraft = min(maxVol, Double(session.playerStatus.effectiveVolume))
                        } else {
                            let committed = localVolumeDraft
                            Task { await session.setVolume(committed) }
                        }
                    },
                    onEditingCancelled: {
                        isDraggingVolume = false
                    }
                )
                .padding(.horizontal, showVolumeStepButtons ? 4 : 8)
                .disabled(!isInteractive)
                .accessibilityLabel(AMRLocalization.string("player.volume", en: "Volume", ru: "Громкость"))
                .accessibilityValue(levelLabel)

                if showVolumeStepButtons {
                    Button {
                        HapticsManager.selection()
                        Task { await session.stepVolume(by: 1) }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(OLEDTheme.primaryText)
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.08), in: Circle())
                            .frame(width: 38, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PWAScaleButtonStyle(pressedScale: 0.88))
                    .disabled(!isInteractive)
                    .accessibilityLabel(AMRLocalization.string("volume.step_up", en: "Volume +1%", ru: "Громкость +1%"))
                }

                Text(verbatim: levelLabel)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 32, alignment: .trailing)
                    .padding(.leading, 4)
            }
            .opacity(isInteractive ? 1.0 : 0.45)
        }
        .padding(.horizontal, isDesktopSplit ? 2 : 6)
        .frame(maxWidth: isDesktopSplit ? .infinity : 396, minHeight: 44)
    }

    // MARK: - Helpers

    private func openCurrentTrackAlbum(_ track: TrackInfo) {
        HapticsManager.tap()
        let stub = AlbumInfo(
            id: track.extractedCatalogAlbumId ?? "",
            name: track.album,
            artist: track.artist,
            artwork: track.resolvedArtworkPath
        )
        navigateToResolvedAlbum(stub)
    }

    private func navigateToResolvedAlbum(_ album: AlbumInfo) {
        if let onNavigateToAlbum {
            onNavigateToAlbum(album)
        } else {
            resolvedAlbum = album
            showAlbumSheet = true
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Adaptive Balanced Vertical Distribution (`showsVolume` & Bit-Perfect No-Volume)

private struct PlayerVerticalMetrics {
    let artworkSide: CGFloat
    let headerToArt: CGFloat
    let artToMeta: CGFloat
    let metaToScrub: CGFloat
    let scrubToTransport: CGFloat
    let transportToVolume: CGFloat
    let bottomPad: CGFloat

    init(
        containerWidth: CGFloat,
        containerHeight: CGFloat,
        isDesktopSplit: Bool,
        isModalSheet: Bool,
        showsVolume: Bool
    ) {
        let topPad: CGFloat = isModalSheet ? 4 : (isDesktopSplit ? 18 : 10)
        let baseBottom: CGFloat = isModalSheet ? 12 : (isDesktopSplit ? 16 : 14)
        let grabberH: CGFloat = isModalSheet ? 28 : 0
        let headerH: CGFloat = 36
        let metaH: CGFloat = 64
        let scrubH: CGFloat = 58
        let transportH: CGFloat = 72
        let volumeH: CGFloat = showsVolume ? 42 : 0

        // Keep artwork size strictly constant regardless of whether the volume slider is visible or hidden
        let artHeightRatio: CGFloat = isDesktopSplit ? 0.47 : 0.45
        let maxArt: CGFloat = isDesktopSplit ? 444 : 400
        let resolvedArt = max(180, min(containerWidth, maxArt, containerHeight * artHeightRatio))
        self.artworkSide = resolvedArt

        // Optical offset (+18pt) compensating for the 20pt timestamp row inside `pllScrubberSection`
        // so Scrubber-line -> Play-circle and Play-circle -> Volume-line remain optically symmetrical.
        let symmetryOffset: CGFloat = showsVolume ? 18 : 0
        let fixedTotal = topPad + baseBottom + grabberH + headerH + resolvedArt + metaH + scrubH + transportH + volumeH
        let distributable = max(24, containerHeight - fixedTotal - symmetryOffset)

        if showsVolume {
            let a2m = Self.clamp(distributable * 0.23, min: 14, max: 34)
            let m2s = Self.clamp(distributable * 0.16, min: 12, max: 24)
            let s2t = Self.clamp(distributable * 0.15, min: 12, max: 22)
            self.artToMeta = a2m
            self.metaToScrub = m2s
            self.scrubToTransport = s2t
            self.transportToVolume = s2t + symmetryOffset

            let outerRemainder = max(12, distributable - (a2m + m2s + s2t + s2t))
            self.headerToArt = outerRemainder * 0.52
            self.bottomPad = baseBottom + outerRemainder * 0.48
        } else {
            let a2m = Self.clamp(distributable * 0.25, min: 18, max: 42)
            let m2s = Self.clamp(distributable * 0.18, min: 14, max: 30)
            let s2t = Self.clamp(distributable * 0.19, min: 16, max: 32)
            self.artToMeta = a2m
            self.metaToScrub = m2s
            self.scrubToTransport = s2t
            self.transportToVolume = 0

            let outerRemainder = max(16, distributable - (a2m + m2s + s2t))
            self.headerToArt = outerRemainder * 0.50
            self.bottomPad = baseBottom + outerRemainder * 0.50
        }
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        Swift.min(upper, Swift.max(lower, value))
    }
}

// MARK: - 120 Hz Hardware-Composited Ping-Pong Marquee (`CAKeyframeAnimation`)

/// Runs ping-pong horizontal scrolling directly inside iOS RenderServer (`CAKeyframeAnimation`
/// on `UILabel.layer` at `60–120 Hz` ProMotion) with zero SwiftUI main-thread timer wakeups
/// and zero quantization/layout jitter.
struct AMRPingPongMarqueeTitle: View {
    let text: String
    var fontSize: CGFloat = 20
    var height: CGFloat = 26
    let isActive: Bool

    var body: some View {
        AMRCoreAnimationMarqueeRepresentable(
            text: text,
            fontSize: fontSize,
            isActive: isActive
        )
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
    }
}

private struct AMRCoreAnimationMarqueeRepresentable: UIViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let isActive: Bool

    func makeUIView(context: Context) -> MarqueeHostUIView {
        let view = MarqueeHostUIView()
        view.configure(text: text, fontSize: fontSize, isActive: isActive)
        return view
    }

    func updateUIView(_ uiView: MarqueeHostUIView, context: Context) {
        uiView.configure(text: text, fontSize: fontSize, isActive: isActive)
    }
}

private final class MarqueeHostUIView: UIView {
    private struct AnimSignature: Equatable {
        let text: String
        let fontSize: CGFloat
        let widthBucket: Int
        let isActive: Bool
    }

    private let label = UILabel()
    private let fadeMaskLayer = CAGradientLayer()
    private var currentText: String = ""
    private var currentFontSize: CGFloat = 20
    private var currentIsActive: Bool = true
    private var appliedSignature: AnimSignature?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true
        isUserInteractionEnabled = false
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setContentHuggingPriority(.defaultLow, for: .horizontal)

        label.numberOfLines = 1
        label.textColor = .white
        label.backgroundColor = .clear
        addSubview(label)

        fadeMaskLayer.colors = [
            UIColor.clear.cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.clear.cgColor
        ]
        fadeMaskLayer.locations = [0.0, 0.025, 0.955, 1.0]
        fadeMaskLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        fadeMaskLayer.endPoint = CGPoint(x: 1.0, y: 0.5)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleWillEnterForeground() {
        appliedSignature = nil
        refreshLayoutAndAnimation()
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: ceil(currentFontSize * 1.28))
    }

    func configure(text: String, fontSize: CGFloat, isActive: Bool) {
        let needsUpdate = (currentText != text) || (currentFontSize != fontSize) || (currentIsActive != isActive)
        currentText = text
        currentFontSize = fontSize
        currentIsActive = isActive
        if needsUpdate {
            label.font = .systemFont(ofSize: fontSize, weight: .bold)
            label.text = text
            invalidateIntrinsicContentSize()
            refreshLayoutAndAnimation()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        refreshLayoutAndAnimation()
    }

    private func refreshLayoutAndAnimation() {
        let w = bounds.width
        let h = bounds.height
        guard w > 10, h > 4 else { return }

        let sig = AnimSignature(
            text: currentText,
            fontSize: currentFontSize,
            widthBucket: Int(w.rounded()),
            isActive: currentIsActive
        )

        let measuredWidth = ceil(label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: h)).width)
        let overflow = measuredWidth - w

        guard overflow > 3.0, currentIsActive else {
            appliedSignature = sig
            label.layer.removeAnimation(forKey: "amr.pingpong")
            layer.mask = nil
            label.lineBreakMode = .byTruncatingTail
            label.frame = CGRect(x: 0, y: 0, width: w, height: h)
            return
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fadeMaskLayer.frame = bounds
        if layer.mask !== fadeMaskLayer {
            layer.mask = fadeMaskLayer
        }
        label.lineBreakMode = .byClipping
        label.frame = CGRect(x: 0, y: 0, width: measuredWidth + 4, height: h)
        CATransaction.commit()

        if appliedSignature == sig, label.layer.animation(forKey: "amr.pingpong") != nil {
            return
        }
        appliedSignature = sig

        label.layer.removeAnimation(forKey: "amr.pingpong")
        let distance = overflow + max(18.0, round(w * 0.05))
        let cycleSeconds = min(20.0, max(7.5, Double(distance) / 34.0 + 3.8))

        let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
        anim.values = [0.0, 0.0, -distance, -distance, 0.0, 0.0]
        anim.keyTimes = [0.0, 0.14, 0.48, 0.64, 0.98, 1.0]
        anim.timingFunctions = [
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .linear)
        ]
        anim.duration = cycleSeconds
        anim.repeatCount = .infinity
        anim.isRemovedOnCompletion = false
        anim.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        label.layer.add(anim, forKey: "amr.pingpong")
    }
}

private struct PWAScaleButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
