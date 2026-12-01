import AMRKit
import AVFAudio
import Foundation
import MediaPlayer

/// Public-SDK integration with `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter` (Control Center, AirPods, Watch),
/// and optional foreground hardware volume-button stepping (`AVAudioSession.outputVolume` KVO).
@MainActor
public final class AMRRemoteMediaController {
    private weak var session: AMRSessionStore?
    private var commandsRegistered = false
    private var volumeObservation: NSKeyValueObservation?
    private var lastObservedSystemVolume: Float?
    private var isHardwareVolumeActive = false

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

    private func ensureRemoteCommandsRegistered() {
        guard !commandsRegistered else { return }
        commandsRegistered = true
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.session?.play() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.session?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.session?.togglePlayPause() }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.session?.nextTrack() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.session?.previousTrack() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let target = posEvent.positionTime
            Task { @MainActor in await self?.session?.commitScrub(to: target) }
            return .success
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
