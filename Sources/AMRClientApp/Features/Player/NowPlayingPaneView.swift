import AMRKit
import SwiftUI

/// Strict pure-OLED AMR Now Playing deck reused across both iPhone Portrait tab
/// and iPad Landscape persistent left split-view column.
public struct NowPlayingPaneView: View {
    @Environment(\.amrBottomDockInset) private var bottomDockInset
    @Environment(\.amrIsTabVisible) private var isTabVisible
    @Bindable var session: AMRSessionStore
    public var isModalSheet: Bool
    public var isDesktopSplit: Bool
    public var onDismiss: (() -> Void)?
    public var onOpenTVMode: (() -> Void)?
    public var onNavigateToAlbum: ((AlbumInfo) -> Void)?
    public var onLaunchSonicBridge: ((String) -> Void)?

    #if DEBUG
    @State private var showSignalPath = false
    @State private var showSystemInfo = ProcessInfo.processInfo.arguments.contains("--open-system")
    #else
    @State private var showSignalPath = false
    @State private var showSystemInfo = false
    #endif
    @State private var showTrackActions = false
    @State private var showAlbumSheet = false
    @State private var resolvedAlbum: AlbumInfo?
    @State private var isDraggingVolume = false
    @State private var localVolumeDraft: Double = 0
    @State private var isCuratingVibe = false

    public init(
        session: AMRSessionStore,
        isModalSheet: Bool = false,
        isDesktopSplit: Bool = false,
        onDismiss: (() -> Void)? = nil,
        onOpenTVMode: (() -> Void)? = nil,
        onNavigateToAlbum: ((AlbumInfo) -> Void)? = nil,
        onLaunchSonicBridge: ((String) -> Void)? = nil
    ) {
        self.session = session
        self.isModalSheet = isModalSheet
        self.isDesktopSplit = isDesktopSplit
        self.onDismiss = onDismiss
        self.onOpenTVMode = onOpenTVMode
        self.onNavigateToAlbum = onNavigateToAlbum
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    private var isBitPerfect: Bool {
        session.playerStatus.isBitPerfect ?? true
    }

    private var streamStatusLabel: String? {
        if session.playerStatus.isStreamStalled == true {
            return AMRLocalization.string("player.stream_stalled", en: "Reconnecting stream…", ru: "Восстановление потока…")
        }
        if session.playerStatus.isBuffering == true || session.playerStatus.isStagingBuffer == true {
            return AMRLocalization.string("player.buffering", en: "Buffering Hi-Res stream…", ru: "Буферизация потока…")
        }
        return nil
    }

    public var body: some View {
        let showsVolume = session.playerStatus.isVolumeControlAvailable
        let bottomClearance: CGFloat = isModalSheet
            ? 24
            : (isDesktopSplit ? 24 : max(showsVolume ? 34 : 42, bottomDockInset + 22))
        let maxArtworkSide: CGFloat = isDesktopSplit ? 364 : (isModalSheet ? 320 : (showsVolume ? 302 : 314))
        let artRadius: CGFloat = isDesktopSplit ? 16 : 20

        return ZStack {
            AmbientBackdropView(ambientRGB: session.ambientRGB, style: .playerGlow)

            VStack(spacing: 0) {
                if isModalSheet {
                    Capsule()
                        .fill(OLEDTheme.borderBright)
                        .frame(width: 40, height: 4.5)
                        .padding(.top, 8)
                        .padding(.bottom, 10)
                }

                headerBar

                Spacer(minLength: 14)

                ZStack {
                    ArtworkImageView(
                        artworkPath: session.playerStatus.track?.artworkUrl,
                        transport: session.currentTransport,
                        cornerRadius: artRadius,
                        fallbackSymbol: "hifispeaker.fill"
                    )

                    if let motionURL = session.currentMotionArtworkURL {
                        MotionArtworkOverlayView(
                            videoURL: motionURL,
                            headers: session.currentMotionArtworkHeaders,
                            isPlaying: session.playerStatus.isPlaying && isTabVisible,
                            cornerRadius: artRadius
                        )
                    }
                }
                .frame(maxWidth: maxArtworkSide, maxHeight: maxArtworkSide)
                .aspectRatio(1, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: artRadius, style: .continuous)
                        .stroke(OLEDTheme.artworkStroke, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.75), radius: 24, y: 12)
                .gesture(
                    DragGesture(minimumDistance: 36)
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) * 1.3 else { return }
                            HapticsManager.transportAction()
                            if value.translation.width < -45 {
                                Task { await session.nextTrack() }
                            } else if value.translation.width > 45 {
                                Task { await session.previousTrack() }
                            }
                        }
                )

                if let statusMsg = streamStatusLabel {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).tint(OLEDTheme.cyanICE)
                        Text(statusMsg)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(OLEDTheme.cyanICE)
                    }
                    .padding(.top, 8)
                }

                Spacer(minLength: 12)

                trackMetadataRow

                Spacer(minLength: 16)
                    .frame(maxHeight: isDesktopSplit ? 26 : 30)

                playerControlsDeck
            }
            .padding(.horizontal, isDesktopSplit ? 28 : 22)
            .padding(.top, isModalSheet ? 6 : (isDesktopSplit ? 18 : 14))
            .padding(.bottom, bottomClearance)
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
                    onNavigateToAlbum: onNavigateToAlbum ?? { album in
                        resolvedAlbum = album
                        showAlbumSheet = true
                    },
                    onLaunchSonicBridge: onLaunchSonicBridge
                )
            }
        }
        .sheet(isPresented: $showAlbumSheet) {
            if let resolvedAlbum {
                NavigationStack {
                    AlbumDetailView(session: session, album: resolvedAlbum)
                }
            }
        }
    }

    @ViewBuilder
    private var headerBar: some View {
        if isDesktopSplit {
            HStack(spacing: 8) {
                AMRBrandPillButton(session: session) {
                    showSystemInfo = true
                }

                Spacer(minLength: 8)

                if let dr = session.playerStatus.spectralAnalysis?.ttDrScore {
                    Button {
                        HapticsManager.tap()
                        showSignalPath = true
                    } label: {
                        Text(verbatim: "DR\(dr)")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(dr >= 12 ? OLEDTheme.emerald : (dr >= 8 ? OLEDTheme.amberWarn : OLEDTheme.crimsonLive))
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(
                                (dr >= 12 ? OLEDTheme.emerald : (dr >= 8 ? OLEDTheme.amberWarn : OLEDTheme.crimsonLive)).opacity(0.12),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    (dr >= 12 ? OLEDTheme.emerald : (dr >= 8 ? OLEDTheme.amberWarn : OLEDTheme.crimsonLive)).opacity(0.32),
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    HapticsManager.tap()
                    showSignalPath = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE)
                        Text(session.playerStatus.shortQualityPill.uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.5)
                            .lineLimit(1)
                    }
                    .foregroundStyle(OLEDTheme.primaryText)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        } else {
            HStack(spacing: 8) {
                Button {
                    HapticsManager.tap()
                    showSignalPath = true
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE)
                            .frame(width: 7, height: 7)
                        Text(session.playerStatus.shortQualityPill)
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        if let dr = session.playerStatus.spectralAnalysis?.ttDrScore {
                            Text(verbatim: "DR\(dr)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(dr >= 12 ? OLEDTheme.emerald : OLEDTheme.amberWarn)
                        }
                    }
                    .foregroundStyle(OLEDTheme.primaryText)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(OLEDTheme.surfaceCard, in: Capsule())
                    .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Spacer()

                if let onOpenTVMode {
                    Button {
                        HapticsManager.tap()
                        onOpenTVMode()
                    } label: {
                        Image(systemName: "tv")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(OLEDTheme.primaryText)
                            .frame(width: 34, height: 34)
                            .background(OLEDTheme.surfaceCard, in: Circle())
                            .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AMRLocalization.string("tv.open", en: "TV Mode", ru: "ТВ-режим"))
                }

                if isModalSheet, let onDismiss {
                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(OLEDTheme.primaryText)
                            .frame(width: 34, height: 34)
                            .background(OLEDTheme.surfaceCard, in: Circle())
                            .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var trackMetadataRow: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: isDesktopSplit ? 3 : 4) {
                Text(session.playerStatus.track?.name ?? AMRLocalization.string("player.idle", en: "Not Playing", ru: "Не играет"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(1)

                Button {
                    guard let track = session.playerStatus.track else { return }
                    HapticsManager.tap()
                    Task {
                        let stub = AlbumInfo(
                            id: track.catalogId ?? "",
                            name: track.album,
                            artist: track.artist,
                            artwork: track.artworkUrl
                        )
                        let album = (try? await session.fetchAlbumDetail(forTrack: track)) ?? stub
                        if let onNavigateToAlbum {
                            onNavigateToAlbum(album)
                        } else {
                            resolvedAlbum = album
                            showAlbumSheet = true
                        }
                    }
                } label: {
                    if isDesktopSplit {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.playerStatus.track?.artist ?? "Apple Music")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.76))
                                .lineLimit(1)

                            if let album = session.playerStatus.track?.album, !album.isEmpty {
                                Text(album)
                                    .font(.system(size: 13, weight: .regular))
                                    .foregroundStyle(OLEDTheme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                    } else {
                        HStack(spacing: 4) {
                            Text(
                                [session.playerStatus.track?.artist, session.playerStatus.track?.album]
                                    .compactMap { $0 }
                                    .filter { !$0.isEmpty }
                                    .joined(separator: " — ")
                            )
                            .lineLimit(1)
                            if session.playerStatus.track != nil {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .bold))
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(OLEDTheme.secondaryText)
                    }
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 6)

            if session.isAICuratorEnabled, let track = session.playerStatus.track {
                Button {
                    HapticsManager.transportAction()
                    isCuratingVibe = true
                    Task {
                        defer { isCuratingVibe = false }
                        _ = try? await session.curateAIFromTrack(track, autoPlay: true)
                    }
                } label: {
                    Group {
                        if isCuratingVibe {
                            ProgressView().controlSize(.mini).tint(OLEDTheme.brandPink)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(OLEDTheme.brandPink)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .background(OLEDTheme.surfaceCard, in: Circle())
                    .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isCuratingVibe)
                .accessibilityLabel(AMRLocalization.string("track.action.ai_vibe", en: "AI Mix by Track Vibe", ru: "ИИ-подбор по вайбу трека"))
            }

            Button {
                HapticsManager.tap()
                Task { await session.toggleFavorite() }
            } label: {
                let isFav = session.playerStatus.track?.favorited ?? false
                Image(systemName: isFav ? "heart.fill" : "heart")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isFav ? OLEDTheme.crimsonLive : OLEDTheme.primaryText.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(OLEDTheme.surfaceCard, in: Circle())
                    .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                HapticsManager.tap()
                showTrackActions = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(OLEDTheme.primaryText.opacity(0.9))
                    .frame(width: 36, height: 36)
                    .background(OLEDTheme.surfaceCard, in: Circle())
                    .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                    .overlay(alignment: .topTrailing) {
                        if session.hasCurrentTrackBooklet {
                            Circle()
                                .fill(OLEDTheme.crimsonLive)
                                .frame(width: 7, height: 7)
                                .shadow(color: OLEDTheme.crimsonLive.opacity(0.8), radius: 4)
                                .offset(x: -5, y: 5)
                        }
                    }
            }
            .buttonStyle(.plain)
            .disabled(session.playerStatus.track == nil)
        }
    }

    private var pllScrubberSection: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isTabVisible || !session.playerStatus.isPlaying)) { context in
            let duration = max(1.0, session.scrubberClock.duration)
            let position = session.scrubberClock.position(at: context.date)
            let sliderBinding = Binding<Double>(
                get: { session.scrubberClock.position(at: Date()) },
                set: { newValue in
                    session.updateScrub(to: newValue)
                }
            )

            VStack(spacing: 4) {
                AMRSlimSlider(
                    value: sliderBinding,
                    in: 0...duration,
                    fillTint: OLEDTheme.primaryText,
                    thumbDiameter: 9,
                    activeThumbDiameter: 13
                ) { editing in
                    if editing {
                        session.beginScrub()
                    } else {
                        let target = session.scrubberClock.position(at: Date())
                        Task { await session.commitScrub(to: target) }
                    }
                }
                .accessibilityLabel(AMRLocalization.string("player.scrubber", en: "Playback Position", ru: "Позиция воспроизведения"))
                .accessibilityValue(formatTime(position))

                HStack {
                    Text(verbatim: formatTime(position))
                    Spacer()
                    if session.playerStatus.isRadio {
                        Text("LIVE RADIO")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(OLEDTheme.crimsonLive)
                    } else {
                        Text(verbatim: "-" + formatTime(max(0, duration - position)))
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(OLEDTheme.secondaryText)
            }
        }
    }

    private var playerControlsDeck: some View {
        let showsVolume = session.playerStatus.isVolumeControlAvailable
        return VStack(spacing: 0) {
            pllScrubberSection
                .padding(.bottom, showsVolume ? 18 : 24)

            transportControlsRow

            if showsVolume {
                volumeControlSection
                    .padding(.top, 28)
            }
        }
    }

    private var transportControlsRow: some View {
        HStack(spacing: 24) {
            Button {
                HapticsManager.selection()
                Task { await session.toggleShuffle() }
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(session.playerStatus.shuffle ? OLEDTheme.crimsonLive : OLEDTheme.secondaryText)
                    .frame(width: 28, height: 28)
            }
            .disabled(session.playerStatus.isRadio)
            .opacity(session.playerStatus.isRadio ? 0.35 : 1.0)

            Button {
                HapticsManager.transportAction()
                Task { await session.previousTrack() }
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .frame(width: 36, height: 36)
            }

            Button {
                HapticsManager.transportAction()
                Task { await session.togglePlayPause() }
            } label: {
                Image(systemName: session.playerStatus.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .frame(width: 66, height: 66)
                    .background(OLEDTheme.surfaceElevated, in: Circle())
                    .overlay(Circle().stroke(OLEDTheme.borderBright, lineWidth: 1))
            }

            Button {
                HapticsManager.transportAction()
                Task { await session.nextTrack() }
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .frame(width: 36, height: 36)
            }

            Button {
                HapticsManager.selection()
                Task { await session.cycleRepeat() }
            } label: {
                let repeatIcon = session.playerStatus.repeatMode == "one" ? "repeat.1" : "repeat"
                Image(systemName: repeatIcon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(session.playerStatus.repeatMode != "off" ? OLEDTheme.crimsonLive : OLEDTheme.secondaryText)
                    .frame(width: 28, height: 28)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var volumeControlSection: some View {
        let maxVol = max(10.0, Double(session.playerStatus.effectiveMaxVolume))
        let currentVol = Double(session.playerStatus.effectiveVolume)
        let activeVol = isDraggingVolume ? localVolumeDraft : min(maxVol, currentVol)
        let muted = (session.playerStatus.ampMuted ?? false) || (!session.playerStatus.isExternalAmpActive && session.playerStatus.effectiveVolume == 0)

        return HStack(spacing: 12) {
            Button {
                HapticsManager.tap()
                Task { await session.toggleMute() }
            } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.1.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(muted ? OLEDTheme.amberWarn : OLEDTheme.secondaryText)
                    .frame(width: 38, height: 28, alignment: .leading)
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
                fillTint: OLEDTheme.primaryText.opacity(0.9),
                thumbDiameter: 9,
                activeThumbDiameter: 13
            ) { editing in
                isDraggingVolume = editing
                if editing {
                    localVolumeDraft = min(maxVol, Double(session.playerStatus.effectiveVolume))
                } else {
                    let committed = localVolumeDraft
                    Task { await session.setVolume(committed) }
                }
            }
            .accessibilityLabel(AMRLocalization.string("player.volume", en: "Volume", ru: "Громкость"))
            .accessibilityValue("\(Int(activeVol.rounded()))%")

            Text(verbatim: "\(Int(activeVol.rounded()))%")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(OLEDTheme.secondaryText)
                .frame(width: 38, alignment: .trailing)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
