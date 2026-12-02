import AMRKit
import SwiftUI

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
        onLaunchSonicBridge: ((String) -> Void)? = nil
    ) {
        self.session = session
        self.isModalSheet = isModalSheet
        self.isDesktopSplit = isDesktopSplit
        self.isMotionSuppressed = isMotionSuppressed
        self.onDismiss = onDismiss
        self.onOpenTVMode = onOpenTVMode
        self.onNavigateToAlbum = onNavigateToAlbum
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    private var isStreamLoading: Bool {
        session.playerStatus.isStreamStalled == true
            || session.playerStatus.isBuffering == true
            || session.playerStatus.isStagingBuffer == true
    }

    private var streamLoadingPillText: String? {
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
        let horizPad: CGFloat = isDesktopSplit ? 28 : 20
        let bottomClearance: CGFloat = isModalSheet
            ? 24
            : (isDesktopSplit ? 24 : max(24, bottomDockInset + 14))

        return GeometryReader { geo in
            let containerWidth = max(240, geo.size.width - horizPad * 2)
            let isCompactHeight = geo.size.height < 780
            let heightCapRatio: CGFloat = isDesktopSplit ? 0.42 : (isCompactHeight ? 0.365 : 0.42)
            let absoluteMaxSide: CGFloat = isDesktopSplit ? 380 : 400
            let artworkSide = max(180, min(containerWidth, absoluteMaxSide, geo.size.height * heightCapRatio))
            let artRadius: CGFloat = 16
            let dragScale = max(0.92, 1.0 - abs(artworkDragOffset.width) / 1000.0 - max(0, artworkDragOffset.height) / 1200.0)

            ZStack {
                AmbientBackdropView(ambientRGB: session.ambientRGB, style: .playerGlow)

                VStack(spacing: 0) {
                    if isModalSheet {
                        Capsule()
                            .fill(OLEDTheme.borderBright)
                            .frame(width: 40, height: 4.5)
                            .padding(.top, 8)
                            .padding(.bottom, 8)
                    }

                    headerBar

                    Spacer(minLength: 10)

                    // 1:1 Square Artwork (`min(100%, 400px, 42vh)`, `border-radius: 16px`, `scale(1)`)
                    ZStack {
                        ArtworkImageView(
                            artworkPath: session.playerStatus.track?.artworkUrl,
                            transport: session.currentTransport,
                            cornerRadius: artRadius,
                            fallbackSymbol: "hifispeaker.fill"
                        )

                        if let motionURL = session.currentMotionArtworkURL, !isMotionSuppressed {
                            MotionArtworkOverlayView(
                                videoURL: motionURL,
                                headers: session.currentMotionArtworkHeaders,
                                isPlaying: session.playerStatus.isPlaying && isTabVisible,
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

                    Spacer(minLength: 10)

                    trackMetadataRow

                    Spacer(minLength: 10)

                    pllScrubberSection

                    Spacer(minLength: 10)

                    transportControlsRow

                    if showsVolume {
                        Spacer(minLength: 8)
                        volumeControlSection
                    }
                }
                .padding(.horizontal, horizPad)
                .padding(.top, isModalSheet ? 4 : (isDesktopSplit ? 18 : 10))
                .padding(.bottom, bottomClearance)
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
            }
        }
        .sheet(isPresented: $showAlbumSheet) {
            if let resolvedAlbum {
                NavigationStack {
                    AlbumDetailView(
                        session: session,
                        album: resolvedAlbum,
                        onLaunchSonicBridge: onLaunchSonicBridge
                    )
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")) {
                                showAlbumSheet = false
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Top Header (`header.player-top-header`)

    private var headerBar: some View {
        HStack(spacing: 6) {
            AMRBrandPillButton(session: session) {
                showSystemInfo = true
            }

            Spacer(minLength: 6)

            if let dr = session.playerStatus.spectralAnalysis?.ttDrScore {
                let drColor: Color = dr >= 12 ? OLEDTheme.emerald : (dr >= 8 ? Color(red: 1.0, green: 0.84, blue: 0.04) : OLEDTheme.crimsonLive)
                Button {
                    HapticsManager.tap()
                    showSignalPath = true
                } label: {
                    Text(verbatim: "DR\(dr)")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(drColor)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(drColor.opacity(0.12), in: Capsule())
                        .overlay(Capsule().stroke(drColor.opacity(0.32), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            Button {
                HapticsManager.tap()
                showSignalPath = true
            } label: {
                let tierColor: Color = {
                    switch session.playerStatus.pwaQualityVerificationTier {
                    case .verified: return OLEDTheme.emerald
                    case .warning: return OLEDTheme.amberWarn
                    case .degraded: return OLEDTheme.crimsonLive
                    case .unverified: return OLEDTheme.secondaryText
                    }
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

            if !isDesktopSplit, session.wledSettings != nil {
                Menu {
                    let isEn = session.wledSettings?.enabled ?? false
                    Button {
                        Task { await session.updateWLEDSettings(enabled: !isEn) }
                    } label: {
                        Label(
                            isEn
                                ? AMRLocalization.string("wled.turn_off", en: "Turn Off WLED", ru: "Выключить WLED")
                                : AMRLocalization.string("wled.turn_on", en: "Turn On WLED", ru: "Включить WLED"),
                            systemImage: isEn ? "lightbulb.slash" : "lightbulb.fill"
                        )
                    }
                    ForEach(["vu", "spectrum", "ambilight", "fire", "aurora"], id: \.self) { mode in
                        Button {
                            Task { await session.updateWLEDSettings(enabled: true, mode: mode) }
                        } label: {
                            HStack {
                                Text(mode.uppercased())
                                if session.wledSettings?.mode == mode {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(session.wledSettings?.enabled == true ? OLEDTheme.cyanICE : OLEDTheme.secondaryText)
                        .frame(width: 32, height: 32)
                        .background(OLEDTheme.surfaceCard, in: Circle())
                        .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                }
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
            }

            if isModalSheet, let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(OLEDTheme.primaryText)
                        .frame(width: 32, height: 32)
                        .background(OLEDTheme.surfaceCard, in: Circle())
                        .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Track Metadata Row (`div.track-meta`)

    private var trackMetadataRow: some View {
        let track = session.playerStatus.track
        let titleText = track?.name.isEmpty == false
            ? track!.name
            : AMRLocalization.string("player.idle", en: "Not Playing", ru: "Не играет")
        let artistText = track?.artist.isEmpty == false ? track!.artist : "Apple Music"
        let albumText = track?.album.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isFav = track?.favorited ?? false

        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                AMRPingPongMarqueeTitle(
                    text: titleText,
                    isActive: isTabVisible
                )

                Text(artistText)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .lineLimit(1)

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
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isTabVisible || !session.playerStatus.isPlaying)) { context in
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
                    isIndeterminateLoading: isStreamLoading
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

                HStack(spacing: 8) {
                    Text(verbatim: formatTime(position))
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(OLEDTheme.tertiaryText)

                    Spacer(minLength: 4)

                    if let loadingMsg = streamLoadingPillText {
                        HStack(spacing: 5) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                            Text(loadingMsg)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))

                        Spacer(minLength: 4)
                    }

                    if session.playerStatus.isRadio {
                        Text("LIVE")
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
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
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
        let muted = (session.playerStatus.ampMuted ?? false) || (!isExtAmp && intVol == 0)

        let speakerSymbol: String = {
            if muted || intVol == 0 { return "speaker.slash.fill" }
            if intVol < 50 { return "speaker.wave.1.fill" }
            return "speaker.wave.2.fill"
        }()

        let levelLabel: String = {
            if isExtAmp {
                let rawBrand = (session.playerStatus.ampBrandName ?? "Amp")
                    .split(separator: " ").first.map(String.init) ?? "Amp"
                return muted ? "\(rawBrand) • MUTE" : "\(rawBrand) • \(intVol)%"
            }
            return "\(intVol)%"
        }()

        return HStack(spacing: 12) {
            Button {
                HapticsManager.tap()
                Task { await session.toggleMute() }
            } label: {
                Image(systemName: speakerSymbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(muted ? OLEDTheme.amberWarn : OLEDTheme.secondaryText)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PWAScaleButtonStyle(pressedScale: 0.90))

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
                activeThumbDiameter: 16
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
            .accessibilityValue(levelLabel)

            Text(verbatim: levelLabel)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(OLEDTheme.secondaryText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 34, alignment: .trailing)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: 360, minHeight: 42)
    }

    // MARK: - Helpers

    private func openCurrentTrackAlbum(_ track: TrackInfo) {
        HapticsManager.tap()
        let stub = AlbumInfo(
            id: track.extractedCatalogAlbumId ?? "",
            name: track.album,
            artist: track.artist,
            artwork: track.artworkUrl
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

// MARK: - Ping-Pong Single-Line Marquee (`titleMarqueeScroll`)

private struct AMRPingPongMarqueeTitle: View {
    let text: String
    let isActive: Bool

    @State private var containerWidth: CGFloat = 0
    @State private var textWidth: CGFloat = 0

    private var overflow: CGFloat {
        max(0, textWidth - containerWidth)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                if overflow > 3 && isActive {
                    let distance = overflow + max(20, round(w * 0.055))
                    let cycleSeconds = min(20.0, max(7.0, Double(distance) / 36.0 + 3.6))
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                        let phase = ctx.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: cycleSeconds) / cycleSeconds
                        let fraction: CGFloat = {
                            if phase < 0.12 { return 0 }
                            if phase < 0.46 {
                                let p = (phase - 0.12) / 0.34
                                return CGFloat(0.5 - 0.5 * cos(p * .pi))
                            }
                            if phase < 0.62 { return 1 }
                            if phase < 0.94 {
                                let p = (phase - 0.62) / 0.32
                                return CGFloat(0.5 + 0.5 * cos(p * .pi))
                            }
                            return 0
                        }()
                        Text(text)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(OLEDTheme.primaryText)
                            .fixedSize(horizontal: true, vertical: false)
                            .offset(x: -distance * fraction)
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.025),
                                .init(color: .black, location: 0.955),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                } else {
                    Text(text)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(OLEDTheme.primaryText)
                        .lineLimit(1)
                }
            }
            .frame(width: w, height: 25, alignment: .leading)
            .clipped()
            .onAppear { containerWidth = w }
            .onChange(of: w) { _, newW in containerWidth = newW }
        }
        .frame(height: 25)
        .background {
            Text(text)
                .font(.system(size: 20, weight: .bold))
                .fixedSize(horizontal: true, vertical: false)
                .hidden()
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { measured in
                    textWidth = measured
                }
        }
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
