import AMRKit
import AVFAudio
import Foundation
import ImageIO
import MediaPlayer
import UIKit

/// Native `Music.app`-grade Lock Screen, Dynamic Island, Control Center, Apple Watch, AirPods,
/// and Lock Screen / background Hardware Volume integration powered by `MPNowPlayingInfoCenter`,
/// `MPRemoteCommandCenter`, `MPVolumeView`, and a demand-driven `-130 dBFS` `.playback` keepalive session.
@MainActor
public final class AMRRemoteMediaController {
    private weak var session: AMRSessionStore?
    private var commandsRegistered = false
    private var volumeObservation: NSKeyValueObservation?
    private var lastObservedSystemVolume: Float?
    private var targetProgrammaticVolume: Float?
    private var ignoreVolumeEventsUntil: ContinuousClock.Instant = .now
    private var isHardwareVolumeActive = false
    private weak var hiddenVolumeView: MPVolumeView?

    private let keepaliveWorker = AudioKeepaliveWorker(wavData: makeInaudibleKeepaliveWAVData())
    private var keepaliveGeneration: UInt64 = 0
    private var isAudioInterrupted = false
    private var hasHadActiveSessionInConnection = false
    private var isWithinPausedStandbyWindow = true
    private var lastSyncedActivelyPlaying = false
    private var keepalivePauseGraceTask: Task<Void, Never>?
    private var pausedStandbyExpiryTask: Task<Void, Never>?
    private var nowPlayingClearGraceTask: Task<Void, Never>?
    private var lastKnownNowPlayingInfo: [String: Any]?
    private var lastTrackedStatusSignature: String = ""

    private var cachedArtworkPath: String?
    private var cachedArtworkTrackSignature: String?
    private var inFlightArtworkPath: String?
    private var cachedMediaArtwork: MPMediaItemArtwork?

    nonisolated(unsafe) private var notificationTokens: [NSObjectProtocol] = []
    public var onRemoteCommandCompleted: (@MainActor (AMRSessionStore) async -> Void)?

    public init() {
        registerAudioSessionNotifications()
    }

    deinit {
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    public func bind(to session: AMRSessionStore) {
        self.session = session
    }

    public func tearDownOnTerminate() {
        keepalivePauseGraceTask?.cancel()
        keepalivePauseGraceTask = nil
        nowPlayingClearGraceTask?.cancel()
        nowPlayingClearGraceTask = nil
        pausedStandbyExpiryTask?.cancel()
        pausedStandbyExpiryTask = nil
        lastKnownNowPlayingInfo = nil
        hasHadActiveSessionInConnection = false
        lastSyncedActivelyPlaying = false
        stopKeepalivePlaybackSession()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        disableRemoteCommandsIfNeeded()
        updateHardwareVolumeObservation(enabled: false)
    }

    public func sync(
        with session: AMRSessionStore,
        isSceneActive: Bool? = nil,
        allowBackgroundReactivation: Bool = false
    ) {
        self.session = session
        let activeScene = isSceneActive ?? (UIApplication.shared.applicationState == .active)

        let isConnected: Bool
        let isTransientReconnect: Bool
        switch session.connectionState {
        case .connected:
            isConnected = true
            isTransientReconnect = false
        case .demo:
            // Keep `.playback` keepalive & hardware volume interception inactive in offline Demo Mode
            // so local iOS audio and system volume are never touched without a paired Mac renderer.
            isConnected = false
            isTransientReconnect = false
        case .connecting, .authenticating, .reconnecting, .failed, .disconnected:
            isConnected = false
            isTransientReconnect = !session.isDemoMode
                && !session.isServerUnreachable
                && session.hasEstablishedSessionForActiveHost
                && session.deviceAuth?.removed != true
        case .awaitingApproval:
            isConnected = false
            isTransientReconnect = false
        }

        let serverReachable = isConnected || isTransientReconnect
        let allowsLockScreen = session.preferLockScreenControls
            && (session.deviceAuth?.lockScreenControls ?? true)
            && session.deviceAuth?.removed != true
        let isStopped = session.playerStatus.playerState
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() == "stopped"
        let track = session.playerStatus.track
        let hasTrack = (track?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        let isBuffering = (session.playerStatus.isBuffering ?? false)
            || (session.playerStatus.isStagingBuffer ?? false)
        let isActivelyPlaying = session.playerStatus.isPlaying || isBuffering

        let wantsHardwareVolume = session.preferHardwareVolumeControls
            && session.playerStatus.isVolumeControlAvailable
            && session.deviceAuth?.removed != true
        let wantsRemoteSurface = allowsLockScreen || wantsHardwareVolume

        // Hard teardown when disconnected/unreachable or user disabled remote surfaces
        guard serverReachable && wantsRemoteSurface else {
            keepalivePauseGraceTask?.cancel()
            keepalivePauseGraceTask = nil
            nowPlayingClearGraceTask?.cancel()
            nowPlayingClearGraceTask = nil
            pausedStandbyExpiryTask?.cancel()
            pausedStandbyExpiryTask = nil
            lastKnownNowPlayingInfo = nil
            hasHadActiveSessionInConnection = false
            isWithinPausedStandbyWindow = false
            lastSyncedActivelyPlaying = false
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            MPNowPlayingInfoCenter.default().playbackState = .stopped
            disableRemoteCommandsIfNeeded()
            updateHardwareVolumeObservation(enabled: false)
            stopKeepalivePlaybackSession()
            return
        }

        let trackSig = "\(track?.id ?? "")|\(track?.name ?? "")"
        if trackSig != lastTrackedStatusSignature {
            lastTrackedStatusSignature = trackSig
            if hasTrack && !isStopped {
                isWithinPausedStandbyWindow = true
                hasHadActiveSessionInConnection = true
            }
        }
        if !isStopped && hasTrack {
            hasHadActiveSessionInConnection = true
            if activeScene || isActivelyPlaying {
                isWithinPausedStandbyWindow = true
            }
        }

        // 1. Manage `.playback` background keepalive lifecycle:
        // CRITICAL: Never deactivate `AVAudioSession` on transient `"stopped"` / empty-track gaps or pauses
        // (in background mode `setActive(false)` is irreversible until foregrounded again), BUT pause
        // `AVAudioPlayer` whenever remote playback is genuinely paused/stopped so iOS Lock Screen
        // always shows Play (triangle ▶) instead of Pause/Stop (❚❚ / ■) matching the in-app player!
        let shouldKeepPlaybackSessionAlive: Bool
        let desiredKeepaliveMode: KeepaliveMode
        if !isStopped && hasTrack && isActivelyPlaying {
            keepalivePauseGraceTask?.cancel()
            keepalivePauseGraceTask = nil
            pausedStandbyExpiryTask?.cancel()
            pausedStandbyExpiryTask = nil
            isWithinPausedStandbyWindow = true
            lastSyncedActivelyPlaying = true
            shouldKeepPlaybackSessionAlive = true
            desiredKeepaliveMode = isAudioInterrupted ? .paused : .playing
        } else if hasHadActiveSessionInConnection && isWithinPausedStandbyWindow {
            schedulePausedStandbyExpiryIfNeeded()
            shouldKeepPlaybackSessionAlive = true
            if isStopped && lastSyncedActivelyPlaying && !isAudioInterrupted {
                // Brief 1.5s bridge across macOS Music.app's 200-900ms `"stopped"` gap between tracks
                // before pausing silent audio output so background track transitions never stall.
                scheduleKeepalivePauseAfterStopGapIfNeeded()
                desiredKeepaliveMode = .playing
            } else {
                keepalivePauseGraceTask?.cancel()
                keepalivePauseGraceTask = nil
                lastSyncedActivelyPlaying = false
                desiredKeepaliveMode = .paused
            }
        } else if activeScene && isConnected && wantsHardwareVolume && hasTrack && !isStopped {
            keepalivePauseGraceTask?.cancel()
            keepalivePauseGraceTask = nil
            pausedStandbyExpiryTask?.cancel()
            pausedStandbyExpiryTask = nil
            lastSyncedActivelyPlaying = false
            shouldKeepPlaybackSessionAlive = true
            desiredKeepaliveMode = .paused
        } else {
            keepalivePauseGraceTask?.cancel()
            keepalivePauseGraceTask = nil
            pausedStandbyExpiryTask?.cancel()
            pausedStandbyExpiryTask = nil
            lastSyncedActivelyPlaying = false
            shouldKeepPlaybackSessionAlive = false
            desiredKeepaliveMode = .inactive
        }

        let effectiveKeepaliveMode: KeepaliveMode = isAudioInterrupted
            ? (shouldKeepPlaybackSessionAlive ? .paused : .inactive)
            : desiredKeepaliveMode
        // Avoid activating a brand-new `AVAudioSession` while already backgrounded (`!pla` error -561015905),
        // unless explicitly resuming after a system audio interruption or media services restart.
        if activeScene || allowBackgroundReactivation || effectiveKeepaliveMode != .playing || hasHadActiveSessionInConnection {
            applyKeepaliveMode(effectiveKeepaliveMode, allowNewActivation: activeScene || allowBackgroundReactivation)
        }

        // 2. Populate native `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` (1:1 `Music.app` Lock Screen & Dynamic Island)
        if !isStopped && allowsLockScreen,
           let track,
           !track.name.isEmpty {
            nowPlayingClearGraceTask?.cancel()
            nowPlayingClearGraceTask = nil

            ensureRemoteCommandsRegistered()
            MPRemoteCommandCenter.shared().likeCommand.isActive = track.favorited

            let safeDuration = session.playerStatus.duration.isFinite ? max(0, session.playerStatus.duration) : 0
            let rawElapsed: Double = {
                if session.scrubberClock.duration > 0 {
                    return session.scrubberClock.position()
                }
                return session.playerStatus.position
            }()
            let safeElapsed = rawElapsed.isFinite
                ? (safeDuration > 0 ? min(max(0, rawElapsed), safeDuration) : max(0, rawElapsed))
                : 0
            let effectiveRate = (session.playerStatus.isPlaying && !isBuffering) ? 1.0 : 0.0

            var info: [String: Any] = [
                MPMediaItemPropertyTitle: track.name,
                MPMediaItemPropertyArtist: track.artist,
                MPMediaItemPropertyAlbumTitle: track.album,
                MPMediaItemPropertyPlaybackDuration: safeDuration,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: safeElapsed,
                MPNowPlayingInfoPropertyPlaybackRate: effectiveRate,
                MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
                MPNowPlayingInfoPropertyIsLiveStream: (session.playerStatus.isRadio && safeDuration <= 1 && isActivelyPlaying)
            ]

            let artPath = track.resolvedArtworkPath
            let trackSig = track.canonicalTrackSignature
            let isSameTrackUpgrade = !trackSig.isEmpty && trackSig == cachedArtworkTrackSignature && cachedMediaArtwork != nil
            if artPath != cachedArtworkPath {
                if !isSameTrackUpgrade {
                    cachedMediaArtwork = nil
                }
                cachedArtworkPath = artPath.isEmpty ? nil : artPath
                cachedArtworkTrackSignature = trackSig.isEmpty ? nil : trackSig
            }
            if !artPath.isEmpty, let cachedMediaArtwork {
                info[MPMediaItemPropertyArtwork] = cachedMediaArtwork
            }
            if !artPath.isEmpty && (cachedMediaArtwork == nil || isSameTrackUpgrade) && inFlightArtworkPath != artPath {
                loadNowPlayingArtwork(for: artPath, session: session)
            }
            lastKnownNowPlayingInfo = info
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            MPNowPlayingInfoCenter.default().playbackState = (effectiveRate > 0) ? .playing : .paused
        } else if !allowsLockScreen {
            nowPlayingClearGraceTask?.cancel()
            nowPlayingClearGraceTask = nil
            lastKnownNowPlayingInfo = nil
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            MPNowPlayingInfoCenter.default().playbackState = .stopped
            disableRemoteCommandsIfNeeded()
        } else if var heldInfo = lastKnownNowPlayingInfo {
            // Hold the Lock Screen platter smoothly across macOS Music.app's 200–900ms `"stopped"` gap
            // between tracks so "No Audio" never flashes and the Lock Screen window never vanishes!
            ensureRemoteCommandsRegistered()
            heldInfo[MPNowPlayingInfoPropertyPlaybackRate] = 0.0
            heldInfo[MPNowPlayingInfoPropertyIsLiveStream] = false
            if let dur = heldInfo[MPMediaItemPropertyPlaybackDuration] as? Double, dur > 0,
               let pos = heldInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, pos > dur - 3.0 {
                heldInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = dur
            }
            lastKnownNowPlayingInfo = heldInfo
            MPNowPlayingInfoCenter.default().nowPlayingInfo = heldInfo
            MPNowPlayingInfoCenter.default().playbackState = .paused
            scheduleNowPlayingClearAfterGenuineStopIfNeeded()
        } else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            MPNowPlayingInfoCenter.default().playbackState = .stopped
            disableRemoteCommandsIfNeeded()
        }

        // 3. Hardware Volume +/- interception (works in-app, in background, and on Lock Screen!)
        let shouldObserveHardwareVolume = wantsHardwareVolume && shouldKeepPlaybackSessionAlive && !isAudioInterrupted
        updateHardwareVolumeObservation(enabled: shouldObserveHardwareVolume)
    }

    // MARK: - Demand-Driven `.playback` Keepalive (`-130 dBFS` Sub-LSB PCM off Main Thread)

    private func applyKeepaliveMode(_ mode: KeepaliveMode, allowNewActivation: Bool) {
        keepaliveGeneration &+= 1
        let gen = keepaliveGeneration
        let worker = keepaliveWorker
        Task.detached(priority: .utility) { [weak self] in
            let result = await worker.applyDesiredMode(
                mode,
                generation: gen,
                allowNewActivation: allowNewActivation
            )
            if result.didActivate || result.didChangePlayback {
                await MainActor.run {
                    if let existing = MPNowPlayingInfoCenter.default().nowPlayingInfo {
                        MPNowPlayingInfoCenter.default().nowPlayingInfo = existing
                        let rate = (existing[MPNowPlayingInfoPropertyPlaybackRate] as? Double) ?? 0.0
                        MPNowPlayingInfoCenter.default().playbackState = (rate > 0) ? .playing : .paused
                    }
                    if result.didActivate {
                        _ = self?.ensureHiddenVolumeViewAttached()
                    }
                }
            }
        }
    }

    private func stopKeepalivePlaybackSession() {
        keepalivePauseGraceTask?.cancel()
        keepalivePauseGraceTask = nil
        keepaliveGeneration &+= 1
        let gen = keepaliveGeneration
        let worker = keepaliveWorker
        Task.detached(priority: .utility) {
            _ = await worker.applyDesiredMode(.inactive, generation: gen)
        }
    }

    private func scheduleKeepalivePauseAfterStopGapIfNeeded() {
        guard keepalivePauseGraceTask == nil else { return }
        keepalivePauseGraceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled, let self else { return }
            self.keepalivePauseGraceTask = nil
            self.lastSyncedActivelyPlaying = false
            if let s = self.session {
                self.sync(with: s)
            } else {
                self.applyKeepaliveMode(.paused, allowNewActivation: false)
            }
        }
    }

    private func scheduleNowPlayingClearAfterGenuineStopIfNeeded() {
        guard nowPlayingClearGraceTask == nil else { return }
        nowPlayingClearGraceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self else { return }
            self.nowPlayingClearGraceTask = nil
            guard let s = self.session else {
                self.lastKnownNowPlayingInfo = nil
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                MPNowPlayingInfoCenter.default().playbackState = .stopped
                self.disableRemoteCommandsIfNeeded()
                return
            }
            let stillStopped = s.playerStatus.playerState
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() == "stopped"
            let hasTrack = (s.playerStatus.track?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            if stillStopped || !hasTrack {
                self.lastKnownNowPlayingInfo = nil
                MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
                MPNowPlayingInfoCenter.default().playbackState = .stopped
                self.disableRemoteCommandsIfNeeded()
            }
        }
    }

    private func schedulePausedStandbyExpiryIfNeeded() {
        guard pausedStandbyExpiryTask == nil else { return }
        pausedStandbyExpiryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(900))
            guard !Task.isCancelled, let self else { return }
            self.pausedStandbyExpiryTask = nil
            self.isWithinPausedStandbyWindow = false
            if let s = self.session {
                self.sync(with: s)
            } else {
                self.stopKeepalivePlaybackSession()
            }
        }
    }

    private func registerAudioSessionNotifications() {
        let nc = NotificationCenter.default

        let interruptionToken = nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                let worker = self.keepaliveWorker
                switch type {
                case .began:
                    self.isAudioInterrupted = true
                    Task.detached(priority: .utility) {
                        await worker.pauseForInterruption()
                    }
                case .ended:
                    self.isAudioInterrupted = false
                    await worker.markSessionInactive()
                    if let s = self.session {
                        self.sync(with: s, allowBackgroundReactivation: true)
                    }
                @unknown default:
                    break
                }
            }
        }

        let routeToken = nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Suppress volume delta spikes when AirPods / Bluetooth routes connect or disconnect!
                self.ignoreVolumeEventsUntil = ContinuousClock.now + .milliseconds(500)
                self.targetProgrammaticVolume = nil
                self.lastObservedSystemVolume = AVAudioSession.sharedInstance().outputVolume
            }
        }

        let resetToken = nc.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.commandsRegistered = false
                let worker = self.keepaliveWorker
                await worker.resetAfterMediaServicesRestart()
                if let s = self.session {
                    self.sync(with: s, allowBackgroundReactivation: true)
                }
            }
        }

        notificationTokens = [interruptionToken, routeToken, resetToken]
    }

    /// Synthesizes a 2.0-second, 8 kHz, 16-bit mono WAV buffer with ±1 LSB (`-90.3 dBFS`) alternating samples
    /// (zero DC offset, `-130.3 dBFS` after `0.01` player gain — completely inaudible yet active to `mediaserverd`).
    nonisolated private static func makeInaudibleKeepaliveWAVData() -> Data {
        let sampleRate: UInt32 = 8000
        let sampleCount = Int(sampleRate) * 2
        let dataBytes = UInt32(sampleCount * 2)
        let riffChunkSize = 36 + dataBytes
        let byteRate = sampleRate * 2
        let blockAlign: UInt16 = 2
        let bitsPerSample: UInt16 = 16

        var wav = Data(capacity: 44 + Int(dataBytes))
        wav.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        withUnsafeBytes(of: riffChunkSize.littleEndian) { wav.append(contentsOf: $0) }
        wav.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        wav.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        withUnsafeBytes(of: UInt32(16).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(1).littleEndian) { wav.append(contentsOf: $0) } // PCM
        withUnsafeBytes(of: UInt16(1).littleEndian) { wav.append(contentsOf: $0) } // Mono
        withUnsafeBytes(of: sampleRate.littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: byteRate.littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: blockAlign.littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: bitsPerSample.littleEndian) { wav.append(contentsOf: $0) }
        wav.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        withUnsafeBytes(of: dataBytes.littleEndian) { wav.append(contentsOf: $0) }

        var samples = [Int16](repeating: 0, count: sampleCount)
        for i in 0..<sampleCount {
            samples[i] = (i & 1) == 0 ? 1 : -1
        }
        samples.withUnsafeBytes { wav.append(contentsOf: $0) }
        return wav
    }

    // MARK: - High-Resolution Lock Screen Artwork (`1024px` off-main-thread decode)

    private func loadNowPlayingArtwork(for artPath: String, session: AMRSessionStore) {
        inFlightArtworkPath = artPath
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.inFlightArtworkPath == artPath {
                    self.inFlightArtworkPath = nil
                }
            }

            let image: UIImage?
            if let bundled = ArtworkCacheManager.bundledAssetName(for: artPath),
               let bundledImg = UIImage(named: bundled) {
                image = bundledImg
            } else if let data = await session.resolveRawArtworkData(for: artPath) {
                image = await Self.decodeArtworkOffMainThread(data: data, maxPixelSize: 1024)
            } else {
                image = nil
            }
            guard let image, self.cachedArtworkPath == artPath else { return }
            let artwork = Self.makeMediaArtwork(image: image, boundsSize: image.size)
            self.cachedMediaArtwork = artwork
            self.lastKnownNowPlayingInfo?[MPMediaItemPropertyArtwork] = artwork
            if var current = MPNowPlayingInfoCenter.default().nowPlayingInfo {
                current[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = current
            }
        }
    }

    nonisolated private static func decodeArtworkOffMainThread(data: Data, maxPixelSize: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let src = CGImageSourceCreateWithData(data as CFData, nil),
               let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) {
                return UIImage(cgImage: cg)
            }
            return UIImage(data: data)
        }.value
    }

    /// Creates `MPMediaItemArtwork` in a `nonisolated` context so Swift 6 never injects a `@MainActor`
    /// runtime executor assertion into `requestHandler` (which `MediaPlayer` invokes on a background queue).
    nonisolated private static func makeMediaArtwork(image: UIImage, boundsSize: CGSize) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: boundsSize) { _ in image }
    }

    // MARK: - `MPRemoteCommandCenter` Targets

    nonisolated private static func registerCommandTarget(
        on command: MPRemoteCommand,
        action: @escaping @Sendable () -> Void
    ) {
        command.isEnabled = true
        command.addTarget { _ in
            action()
            return .success
        }
    }

    nonisolated private static func registerSeekCommandTarget(
        on command: MPChangePlaybackPositionCommand,
        action: @escaping @Sendable (TimeInterval) -> Void
    ) {
        command.isEnabled = true
        command.addTarget { event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            action(posEvent.positionTime)
            return .success
        }
    }

    private func ensureRemoteCommandsRegistered() {
        guard !commandsRegistered else { return }
        commandsRegistered = true
        let center = MPRemoteCommandCenter.shared()

        Self.registerCommandTarget(on: center.playCommand) { [weak self] in
            Task { @MainActor in
                guard let self, let s = self.session else { return }
                await s.play()
                self.sync(with: s)
                await self.onRemoteCommandCompleted?(s)
            }
        }

        Self.registerCommandTarget(on: center.pauseCommand) { [weak self] in
            Task { @MainActor in
                guard let self, let s = self.session else { return }
                await s.pause()
                self.sync(with: s)
                await self.onRemoteCommandCompleted?(s)
            }
        }

        // Explicitly keep `stopCommand` disabled (matching Apple Music.app) so iOS Lock Screen
        // always presents Play (▶) / Pause (❚❚) rather than a square Stop (■) glyph.
        center.stopCommand.removeTarget(nil)
        center.stopCommand.isEnabled = false

        Self.registerCommandTarget(on: center.togglePlayPauseCommand) { [weak self] in
            Task { @MainActor in
                guard let self, let s = self.session else { return }
                await s.togglePlayPause()
                self.sync(with: s)
                await self.onRemoteCommandCompleted?(s)
            }
        }

        Self.registerCommandTarget(on: center.nextTrackCommand) { [weak self] in
            Task { @MainActor in
                guard let self, let s = self.session else { return }
                await s.nextTrack()
                self.sync(with: s)
                await self.onRemoteCommandCompleted?(s)
            }
        }

        Self.registerCommandTarget(on: center.previousTrackCommand) { [weak self] in
            Task { @MainActor in
                guard let self, let s = self.session else { return }
                await s.previousTrack()
                self.sync(with: s)
                await self.onRemoteCommandCompleted?(s)
            }
        }

        Self.registerSeekCommandTarget(on: center.changePlaybackPositionCommand) { [weak self] target in
            Task { @MainActor in
                guard let self, let s = self.session else { return }
                await s.ensureReadyForBackgroundIntent()
                await s.commitScrub(to: target)
                self.sync(with: s)
                await self.onRemoteCommandCompleted?(s)
            }
        }

        center.likeCommand.localizedTitle = AMRLocalization.string("player.favorite", en: "Favorite", ru: "В избранное")
        center.likeCommand.localizedShortTitle = AMRLocalization.string("player.favorite_short", en: "Favorite", ru: "Избранное")
        Self.registerCommandTarget(on: center.likeCommand) { [weak self] in
            Task { @MainActor in
                guard let self, let s = self.session else { return }
                await s.ensureReadyForBackgroundIntent()
                await s.toggleFavorite(awaitAck: true)
                self.sync(with: s)
                await self.onRemoteCommandCompleted?(s)
            }
        }
    }

    private func disableRemoteCommandsIfNeeded() {
        guard commandsRegistered else { return }
        commandsRegistered = false
        let center = MPRemoteCommandCenter.shared()
        for cmd: MPRemoteCommand in [
            center.playCommand,
            center.pauseCommand,
            center.stopCommand,
            center.togglePlayPauseCommand,
            center.nextTrackCommand,
            center.previousTrackCommand,
            center.changePlaybackPositionCommand,
            center.likeCommand
        ] {
            cmd.removeTarget(nil)
            cmd.isEnabled = false
        }
    }

    // MARK: - Foreground + Lock Screen Hardware Volume Interception (`MPVolumeView` + KVO)

    private func ensureHiddenVolumeViewAttached() -> UISlider? {
        if let existing = hiddenVolumeView, existing.window != nil {
            return existing.subviews.compactMap { $0 as? UISlider }.first
        }
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive || $0.activationState == .background }),
              let window = windowScene.keyWindow ?? windowScene.windows.first else {
            return hiddenVolumeView?.subviews.compactMap { $0 as? UISlider }.first
        }

        let vv = hiddenVolumeView ?? {
            let v = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 24, height: 24))
            v.alpha = 0.0101
            v.isUserInteractionEnabled = false
            v.clipsToBounds = true
            return v
        }()
        if vv.superview !== window {
            window.addSubview(vv)
        }
        hiddenVolumeView = vv
        return vv.subviews.compactMap { $0 as? UISlider }.first
    }

    private func recenterSystemVolumeIfPinnedAtEdge(_ currentVolume: Float) {
        guard currentVolume <= 0.09 || currentVolume >= 0.91 else { return }
        guard let slider = ensureHiddenVolumeViewAttached() else { return }
        targetProgrammaticVolume = 0.5
        ignoreVolumeEventsUntil = ContinuousClock.now + .milliseconds(380)
        slider.setValue(0.5, animated: false)
        slider.sendActions(for: .valueChanged)
    }

    private func updateHardwareVolumeObservation(enabled: Bool) {
        if !enabled {
            if isHardwareVolumeActive {
                isHardwareVolumeActive = false
                volumeObservation?.invalidate()
                volumeObservation = nil
                lastObservedSystemVolume = nil
                targetProgrammaticVolume = nil
                hiddenVolumeView?.removeFromSuperview()
                hiddenVolumeView = nil
            }
            return
        }

        _ = ensureHiddenVolumeViewAttached()
        let audioSession = AVAudioSession.sharedInstance()

        guard !isHardwareVolumeActive else {
            if lastObservedSystemVolume == nil {
                lastObservedSystemVolume = audioSession.outputVolume
            }
            return
        }

        isHardwareVolumeActive = true
        let initialVol = audioSession.outputVolume
        lastObservedSystemVolume = initialVol

        volumeObservation = audioSession.observe(\.outputVolume, options: [.new]) { [weak self] observed, _ in
            let newVol = observed.outputVolume
            Task { @MainActor [weak self] in
                guard let self, self.isHardwareVolumeActive else { return }

                if let target = self.targetProgrammaticVolume {
                    if abs(newVol - target) < 0.045 {
                        self.lastObservedSystemVolume = newVol
                        self.targetProgrammaticVolume = nil
                        return
                    }
                    if ContinuousClock.now < self.ignoreVolumeEventsUntil && abs(newVol - target) < 0.12 {
                        self.lastObservedSystemVolume = newVol
                        return
                    }
                    self.targetProgrammaticVolume = nil
                }

                if ContinuousClock.now < self.ignoreVolumeEventsUntil {
                    self.lastObservedSystemVolume = newVol
                    return
                }

                if let prev = self.lastObservedSystemVolume {
                    let diff = newVol - prev
                    // Ignore tiny jitter (<0.008) and large audio-route jumps (>0.45)
                    if abs(diff) >= 0.008 && abs(diff) <= 0.45 {
                        let clicks = max(1, min(4, Int((abs(diff) / 0.06).rounded())))
                        let step = (diff > 0 ? 1 : -1) * clicks * 3
                        self.lastObservedSystemVolume = newVol
                        self.recenterSystemVolumeIfPinnedAtEdge(newVol)
                        await self.session?.stepVolume(by: step)
                        return
                    }
                }
                self.lastObservedSystemVolume = newVol
            }
        }
    }
}

private enum KeepaliveMode: Sendable, Equatable {
    case playing
    case paused
    case inactive
}

/// Serialized background worker owning `AVAudioSession` category/activation IPC and `AVAudioPlayer`
/// keepalive playback off `@MainActor` so `mediaserverd` round-trips never block the UI main thread.
private actor AudioKeepaliveWorker {
    private var keepalivePlayer: AVAudioPlayer?
    private var isPlaybackSessionActive = false
    private var latestGeneration: UInt64 = 0
    private let wavData: Data

    init(wavData: Data) {
        self.wavData = wavData
    }

    func applyDesiredMode(_ mode: KeepaliveMode, generation: UInt64, allowNewActivation: Bool = true) -> (didActivate: Bool, didChangePlayback: Bool) {
        guard generation >= latestGeneration else { return (false, false) }
        latestGeneration = generation
        switch mode {
        case .playing:
            if !isPlaybackSessionActive && !allowNewActivation {
                return (false, false)
            }
            return activateSessionAndPlay()
        case .paused:
            if !isPlaybackSessionActive && !allowNewActivation {
                let wasPlaying = keepalivePlayer?.isPlaying == true
                keepalivePlayer?.pause()
                return (false, wasPlaying)
            }
            return activateSessionAndPause()
        case .inactive:
            stopIfNeeded()
            return (false, false)
        }
    }

    func pauseForInterruption() {
        keepalivePlayer?.pause()
    }

    func markSessionInactive() {
        isPlaybackSessionActive = false
    }

    func resetAfterMediaServicesRestart() {
        keepalivePlayer = nil
        isPlaybackSessionActive = false
    }

    private func ensureSessionActive() -> (ok: Bool, didNewlyActivate: Bool) {
        let audioSession = AVAudioSession.sharedInstance()
        // Never interrupt active Room Auto-PEQ microphone measurement!
        if audioSession.category == .record || audioSession.category == .playAndRecord {
            return (false, false)
        }
        var didNewlyActivate = false
        do {
            if audioSession.category != .playback || !audioSession.categoryOptions.isEmpty {
                try audioSession.setCategory(.playback, mode: .default, options: [])
            }
            if !isPlaybackSessionActive {
                try audioSession.setActive(true)
                isPlaybackSessionActive = true
                didNewlyActivate = true
            }
            return (true, didNewlyActivate)
        } catch {
            return (false, false)
        }
    }

    private func activateSessionAndPlay() -> (didActivate: Bool, didChangePlayback: Bool) {
        let status = ensureSessionActive()
        guard status.ok else { return (false, false) }

        if keepalivePlayer == nil {
            if let player = try? AVAudioPlayer(data: wavData, fileTypeHint: AVFileType.wav.rawValue) {
                player.numberOfLoops = -1
                player.volume = 0.01
                player.prepareToPlay()
                keepalivePlayer = player
            }
        }

        var didStart = false
        if let keepalivePlayer, !keepalivePlayer.isPlaying {
            keepalivePlayer.play()
            didStart = true
        }
        return (status.didNewlyActivate, didStart)
    }

    private func activateSessionAndPause() -> (didActivate: Bool, didChangePlayback: Bool) {
        let status = ensureSessionActive()
        guard status.ok else {
            let wasPlaying = keepalivePlayer?.isPlaying == true
            keepalivePlayer?.pause()
            return (false, wasPlaying)
        }
        var didPause = false
        if let keepalivePlayer, keepalivePlayer.isPlaying {
            keepalivePlayer.pause()
            didPause = true
        }
        return (status.didNewlyActivate, didPause)
    }

    private func stopIfNeeded() {
        if let keepalivePlayer, keepalivePlayer.isPlaying {
            keepalivePlayer.stop()
        }
        keepalivePlayer = nil
        guard isPlaybackSessionActive else { return }
        isPlaybackSessionActive = false
        let audioSession = AVAudioSession.sharedInstance()
        if audioSession.category != .record && audioSession.category != .playAndRecord {
            try? audioSession.setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }
}
