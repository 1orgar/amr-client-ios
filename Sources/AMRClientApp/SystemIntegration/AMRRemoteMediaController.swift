import AMRKit
import AVFAudio
import Foundation
import MediaPlayer
import UIKit

/// Public-SDK integration with `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter` (Control Center, AirPods, Watch),
/// and optional foreground hardware volume-button stepping (`AVAudioSession.outputVolume` KVO).
@MainActor
public final class AMRRemoteMediaController {
    private weak var session: AMRSessionStore?
    private var commandsRegistered = false
    private var volumeObservation: NSKeyValueObservation?
    private var lastObservedSystemVolume: Float?
    private var isHardwareVolumeActive = false
    private var cachedArtworkPath: String?
    private var cachedMediaArtwork: MPMediaItemArtwork?

    public init() {}

    public func bind(to session: AMRSessionStore) {
        self.session = session
    }

    public func sync(with session: AMRSessionStore, isSceneActive: Bool) {
        self.session = session

        let isConnected: Bool = {
            switch session.connectionState {
            case .connected, .demo: return true
            default: return false
            }
        }()
        let allowsLockScreen = session.preferLockScreenControls && (session.deviceAuth?.lockScreenControls ?? true)

        if isConnected && allowsLockScreen, let track = session.playerStatus.track, !track.name.isEmpty {
            ensureRemoteCommandsRegistered()
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: track.name,
                MPMediaItemPropertyArtist: track.artist,
                MPMediaItemPropertyAlbumTitle: track.album,
                MPMediaItemPropertyPlaybackDuration: session.playerStatus.duration,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: session.playerStatus.position,
                MPNowPlayingInfoPropertyPlaybackRate: session.playerStatus.isPlaying ? 1.0 : 0.0
            ]
            if session.playerStatus.isRadio {
                info[MPNowPlayingInfoPropertyIsLiveStream] = true
            }
            let artPath = track.artworkUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            if !artPath.isEmpty, artPath == cachedArtworkPath, let cachedMediaArtwork {
                info[MPMediaItemPropertyArtwork] = cachedMediaArtwork
            } else if !artPath.isEmpty {
                loadNowPlayingArtwork(for: artPath, session: session)
            }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        } else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            disableRemoteCommandsIfNeeded()
        }

        let shouldObserveHardwareVolume = isSceneActive
            && isConnected
            && session.preferHardwareVolumeControls
            && session.playerStatus.isVolumeControlAvailable
        updateHardwareVolumeObservation(enabled: shouldObserveHardwareVolume)
    }

    private func loadNowPlayingArtwork(for artPath: String, session: AMRSessionStore) {
        cachedArtworkPath = artPath
        cachedMediaArtwork = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            let image: UIImage?
            if let bundled = ArtworkCacheManager.bundledAssetName(for: artPath),
               let bundledImg = UIImage(named: bundled) {
                image = bundledImg
            } else if let data = await session.resolveRawArtworkData(for: artPath),
                      let decoded = UIImage(data: data) {
                image = decoded
            } else {
                image = nil
            }
            guard let image, self.cachedArtworkPath == artPath else { return }
            let artwork = Self.makeMediaArtwork(image: image, boundsSize: image.size)
            self.cachedMediaArtwork = artwork
            if var current = MPNowPlayingInfoCenter.default().nowPlayingInfo {
                current[MPMediaItemPropertyArtwork] = artwork
                MPNowPlayingInfoCenter.default().nowPlayingInfo = current
            }
        }
    }

    /// Creates `MPMediaItemArtwork` in a `nonisolated` context so Swift 6 never injects a `@MainActor`
    /// runtime executor assertion into `requestHandler` (which `MediaPlayer` invokes on a background queue).
    nonisolated private static func makeMediaArtwork(image: UIImage, boundsSize: CGSize) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: boundsSize) { _ in image }
    }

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
            Task { @MainActor in await self?.session?.play() }
        }

        Self.registerCommandTarget(on: center.pauseCommand) { [weak self] in
            Task { @MainActor in await self?.session?.pause() }
        }

        Self.registerCommandTarget(on: center.togglePlayPauseCommand) { [weak self] in
            Task { @MainActor in await self?.session?.togglePlayPause() }
        }

        Self.registerCommandTarget(on: center.nextTrackCommand) { [weak self] in
            Task { @MainActor in await self?.session?.nextTrack() }
        }

        Self.registerCommandTarget(on: center.previousTrackCommand) { [weak self] in
            Task { @MainActor in await self?.session?.previousTrack() }
        }

        Self.registerSeekCommandTarget(on: center.changePlaybackPositionCommand) { [weak self] target in
            Task { @MainActor in await self?.session?.commitScrub(to: target) }
        }
    }

    private func disableRemoteCommandsIfNeeded() {
        guard commandsRegistered else { return }
        commandsRegistered = false
        let center = MPRemoteCommandCenter.shared()
        for cmd in [
            center.playCommand,
            center.pauseCommand,
            center.togglePlayPauseCommand,
            center.nextTrackCommand,
            center.previousTrackCommand,
            center.changePlaybackPositionCommand
        ] {
            cmd.removeTarget(nil)
            cmd.isEnabled = false
        }
    }

    private func updateHardwareVolumeObservation(enabled: Bool) {
        if !enabled {
            if isHardwareVolumeActive {
                isHardwareVolumeActive = false
                volumeObservation?.invalidate()
                volumeObservation = nil
                lastObservedSystemVolume = nil
            }
            return
        }

        guard !isHardwareVolumeActive else { return }
        isHardwareVolumeActive = true
        let audioSession = AVAudioSession.sharedInstance()
        try? audioSession.setCategory(.ambient, options: [.mixWithOthers])
        try? audioSession.setActive(true)
        lastObservedSystemVolume = audioSession.outputVolume

        volumeObservation = audioSession.observe(\.outputVolume, options: [.new]) { [weak self] observed, _ in
            let newVol = observed.outputVolume
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let prev = self.lastObservedSystemVolume {
                    let diff = newVol - prev
                    if abs(diff) >= 0.01 {
                        let step = diff > 0 ? 3 : -3
                        await self.session?.stepVolume(by: step)
                    }
                }
                self.lastObservedSystemVolume = newVol
            }
        }
    }
}
