import AMRKit
import SwiftUI
import WatchKit

/// Primary Now Playing controller on Apple Watch with Digital Crown volume control,
/// live scrubber progress, dynamic ambient gradient, and tactile transport buttons.
struct WatchNowPlayingView: View {
    @Bindable var session: AMRSessionStore
    let isActiveTab: Bool

    @State private var crownVolume: Double = 0
    @FocusState private var isCrownFocused: Bool
    @State private var showVolumeHUD: Bool = false
    @State private var volumeHUDTask: Task<Void, Never>?

    private var status: PlayerStatus { session.playerStatus }
    private var track: TrackInfo? { status.track }
    private var canControlAmp: Bool {
        session.isDemoMode || (session.deviceAuth?.allowLibraryModification ?? true)
    }
    private var canControlLateNight: Bool {
        session.isDemoMode || (session.deviceAuth?.allowLateNightMode ?? true)
    }
    private var canAdjustVolume: Bool {
        status.isVolumeControlAvailable
            && session.isExternalAmpVolumeInteractive
            && (!status.isExternalAmpActive || canControlAmp)
    }

    private var qualityAccentColor: Color {
        switch status.pwaQualityVerificationTier {
        case .verified:
            return Color(red: 0.28, green: 0.88, blue: 0.54)
        case .conversion:
            return Color(red: 0.75, green: 0.52, blue: 0.99)
        case .warning:
            return Color(red: 1.0, green: 0.76, blue: 0.26)
        case .degraded:
            return Color(red: 1.0, green: 0.36, blue: 0.38)
        case .unverified:
            return .secondary
        }
    }

    private var compactBadgeLabel: String {
        if session.isActiveOutputSDMLink {
            return session.isTrueNativeDSDOutput ? "SDM · DSD" : "SDM-LINK"
        }
        if let badge = status.dspBadge?.trimmingCharacters(in: .whitespacesAndNewlines),
           !badge.isEmpty,
           let mode = status.dspMode,
           mode != "passthrough", !mode.isEmpty {
            return badge.uppercased()
        }
        return status.shortQualityPill.uppercased()
    }

    var body: some View {
        GeometryReader { geo in
            let isCompactWatch = geo.size.height < 185
            let artSide: CGFloat = isCompactWatch ? 38 : 46
            let skipBtnSide: CGFloat = isCompactWatch ? 34 : 38
            let playBtnSide: CGFloat = isCompactWatch ? 42 : 48
            let stackSpacing: CGFloat = isCompactWatch ? 3 : 5

            ZStack {
                WatchAmbientBackground(ambientRGB: session.ambientRGB)

                VStack(spacing: stackSpacing) {
                    // Top row: Artwork + Track metadata + Quality badge
                    HStack(spacing: 8) {
                        WatchArtworkView(
                            artworkPath: track?.resolvedArtworkPath,
                            transport: session.currentTransport,
                            cornerRadius: 8,
                            fallbackSymbol: status.isRadio ? "dot.radiowaves.left.and.right" : "music.note",
                            maxPixelSize: 180,
                            trackSignature: track?.canonicalTrackSignature
                        )
                        .frame(width: artSide, height: artSide)
                        .shadow(color: .black.opacity(0.45), radius: 5, y: 2)

                        VStack(alignment: .leading, spacing: isCompactWatch ? 1 : 2) {
                            Text(track?.name.isEmpty == false ? (track?.name ?? "") : AMRLocalization.string("watch.now_playing.idle", en: "Nothing Playing", ru: "Нет воспроизведения"))
                                .font(.system(size: isCompactWatch ? 12.5 : 13.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            Text(track?.artist.isEmpty == false ? (track?.artist ?? "") : (session.activeHostProfile?.displayName ?? "AMR"))
                                .font(.system(size: isCompactWatch ? 10.5 : 11.5, weight: .regular))
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)

                            HStack(spacing: 4) {
                                Circle()
                                    .fill(qualityAccentColor)
                                    .frame(width: 5, height: 5)
                                Text(compactBadgeLabel)
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(qualityAccentColor)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 4)

                    // Live progress bar (zero-overhead 1 Hz TimelineView)
                    TimelineView(.periodic(from: .now, by: status.isPlaying ? 1.0 : 10.0)) { _ in
                        let dur = max(0, status.duration)
                        let pos = dur > 0 ? min(dur, max(0, session.scrubberClock.position())) : 0
                        let frac = dur > 0 ? (pos / dur) : 0

                        VStack(spacing: 2) {
                            GeometryReader { barGeo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.white.opacity(0.18))
                                    Capsule()
                                        .fill(Color.white.opacity(0.92))
                                        .frame(width: max(0, barGeo.size.width * frac))
                                }
                            }
                            .frame(height: 3.5)

                            HStack {
                                Text(formatClock(pos))
                                Spacer()
                                if status.isRadio && dur <= 0 {
                                    Text(AMRLocalization.string("watch.now_playing.live", en: "LIVE", ru: "ЭФИР"))
                                        .foregroundStyle(.red.opacity(0.9))
                                } else {
                                    Text(formatClock(dur))
                                }
                            }
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.60))
                        }
                    }
                    .padding(.horizontal, 4)

                    // Primary transport buttons
                    HStack(spacing: isCompactWatch ? 8 : 10) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.previousTrack() }
                        } label: {
                            Image(systemName: "backward.fill")
                                .font(.system(size: isCompactWatch ? 14 : 16, weight: .semibold))
                                .frame(width: skipBtnSide, height: skipBtnSide)
                                .background(Color.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AMRLocalization.string("player.prev", en: "Previous Track", ru: "Предыдущий трек"))

                        Button {
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.togglePlayPause() }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: playBtnSide, height: playBtnSide)
                                if status.isBuffering == true && !status.isPlaying {
                                    ProgressView()
                                        .tint(.black)
                                } else {
                                    Image(systemName: status.isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: isCompactWatch ? 18 : 20, weight: .bold))
                                        .foregroundStyle(.black)
                                        .offset(x: status.isPlaying ? 0 : 1.5)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .handGestureShortcut(.primaryAction)
                        .accessibilityLabel(status.isPlaying
                            ? AMRLocalization.string("player.pause", en: "Pause", ru: "Пауза")
                            : AMRLocalization.string("player.play", en: "Play", ru: "Воспроизвести"))

                        Button {
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.nextTrack() }
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.system(size: isCompactWatch ? 14 : 16, weight: .semibold))
                                .frame(width: skipBtnSide, height: skipBtnSide)
                                .background(Color.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AMRLocalization.string("player.next", en: "Next Track", ru: "Следующий трек"))
                    }
                    .padding(.top, isCompactWatch ? 0 : 2)

                    // Bottom quick bar: Favorite + Volume indicator / Mute + Late Night badge
                    HStack(spacing: 8) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.toggleFavorite() }
                        } label: {
                            Image(systemName: (track?.favorited == true) ? "star.fill" : "star")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle((track?.favorited == true) ? Color.yellow : .white.opacity(0.75))
                                .frame(width: 30, height: isCompactWatch ? 24 : 26)
                                .background(Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(track == nil)
                        .accessibilityLabel(AMRLocalization.string("player.favorite", en: "Favorite", ru: "В избранное"))

                        // Volume / Mute pill (Digital Crown rotates this directly)
                        Button {
                            guard canAdjustVolume else { return }
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.toggleMute() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: volumeSymbolName)
                                    .font(.system(size: 11, weight: .semibold))
                                if status.isVolumeControlAvailable {
                                    Text(status.isExternalAmpActive
                                         ? "\(status.effectiveVolume)"
                                         : "\(status.effectiveVolume)%")
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                } else {
                                    Text(AMRLocalization.string("watch.volume.fixed", en: "Fixed", ru: "Фикс."))
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                            }
                            .foregroundStyle(status.ampMuted == true ? .orange : .white.opacity(0.85))
                            .padding(.horizontal, 10)
                            .frame(height: isCompactWatch ? 24 : 26)
                            .background(Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canAdjustVolume)
                        .accessibilityLabel(
                            status.ampMuted == true
                                ? AMRLocalization.string("volume.unmute_a11y", en: "Unmute", ru: "Включить звук")
                                : AMRLocalization.string("volume.mute_a11y", en: "Mute", ru: "Выключить звук")
                        )

                        if status.lateNightDrcEnabled == true && canControlLateNight {
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                Task { await session.toggleLateNightDRC(false) }
                            } label: {
                                Image(systemName: "moon.stars.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.indigo)
                                    .frame(width: 28, height: isCompactWatch ? 24 : 26)
                                    .background(Color.indigo.opacity(0.22), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(AMRLocalization.string("watch.audio.late_night", en: "Late Night DRC", ru: "Ночной режим"))
                        }
                    }
                    .padding(.top, 1)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 2)

                // Floating Digital Crown Volume HUD
                if showVolumeHUD {
                    VStack {
                        HStack(spacing: 6) {
                            Image(systemName: volumeSymbolName)
                                .font(.system(size: 12, weight: .bold))
                            Text(status.isExternalAmpActive
                                 ? "\(status.ampBrandName ?? AMRLocalization.string("watch.audio.amp_short", en: "AMP", ru: "УСИЛ.")) \(Int(crownVolume.rounded()))"
                                 : "\(Int(crownVolume.rounded()))%")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
                        Spacer()
                    }
                    .padding(.top, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .focusable(isActiveTab)
        .focused($isCrownFocused)
        .digitalCrownRotation(
            detent: $crownVolume,
            from: 0,
            through: Double(max(1, status.effectiveMaxVolume)),
            by: 1.0,
            sensitivity: .medium,
            isContinuous: false,
            isHapticFeedbackEnabled: canAdjustVolume
        ) { event in
            guard isActiveTab else { return }
            guard canAdjustVolume else {
                crownVolume = Double(status.effectiveVolume)
                return
            }
            let targetInt = max(0, min(status.effectiveMaxVolume, Int(event.offset.rounded())))
            guard targetInt != status.effectiveVolume else { return }
            session.setVolumeLive(Double(targetInt))
            flashVolumeHUD()
        }
        .onAppear {
            crownVolume = Double(status.effectiveVolume)
            isCrownFocused = isActiveTab
        }
        .onChange(of: isActiveTab) { _, active in
            isCrownFocused = active
        }
        .onChange(of: status.effectiveVolume) { _, newVol in
            let serverVol = Double(newVol)
            if abs(crownVolume - serverVol) >= 0.5 {
                crownVolume = serverVol
            }
        }
    }

    private var volumeSymbolName: String {
        if !status.isVolumeControlAvailable {
            return "lock.fill"
        }
        if status.ampMuted == true || status.effectiveVolume == 0 {
            return "speaker.slash.fill"
        }
        if status.effectiveVolume < 35 {
            return "speaker.wave.1.fill"
        }
        if status.effectiveVolume < 70 {
            return "speaker.wave.2.fill"
        }
        return "speaker.wave.3.fill"
    }

    private func flashVolumeHUD() {
        withAnimation(.easeOut(duration: 0.15)) {
            showVolumeHUD = true
        }
        volumeHUDTask?.cancel()
        volumeHUDTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1300))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) {
                showVolumeHUD = false
            }
        }
    }

    private func formatClock(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
