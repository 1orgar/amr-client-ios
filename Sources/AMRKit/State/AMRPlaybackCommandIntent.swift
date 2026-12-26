import AppIntents
import Foundation

/// Remote transport & DSP actions triggered from iOS Lock Screen, Control Center `ControlWidget`s,
/// Home Screen widgets, Action Button, Apple Watch, and Siri Shortcuts.
public enum AMRPlaybackIntentCommand: String, AppEnum, Sendable {
    case playPause
    case nextTrack
    case previousTrack
    case toggleFavorite
    case playPersonalStation
    case toggleLateNightDRC
    case toggleVoiceDucking
    case toggleStopAfterCurrent
    case toggleAmpPower
    case cycleDSPPreset

    public static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "AMR Action")
    }

    public static var caseDisplayRepresentations: [AMRPlaybackIntentCommand: DisplayRepresentation] {
        [
            .playPause: DisplayRepresentation(title: "Play / Pause", image: .init(systemName: "playpause.fill")),
            .nextTrack: DisplayRepresentation(title: "Next Track", image: .init(systemName: "forward.fill")),
            .previousTrack: DisplayRepresentation(title: "Previous Track", image: .init(systemName: "backward.fill")),
            .toggleFavorite: DisplayRepresentation(title: "Favorite Current Track", image: .init(systemName: "star.fill")),
            .playPersonalStation: DisplayRepresentation(title: "Play My Station", image: .init(systemName: "dot.radiowaves.left.and.right")),
            .toggleLateNightDRC: DisplayRepresentation(title: "Toggle Late Night Mode (DRC)", image: .init(systemName: "moon.stars.fill")),
            .toggleVoiceDucking: DisplayRepresentation(title: "Toggle Audio Ducking (-80%)", image: .init(systemName: "speaker.wave.1.fill")),
            .toggleStopAfterCurrent: DisplayRepresentation(title: "Stop After Current Track", image: .init(systemName: "stop.circle.fill")),
            .toggleAmpPower: DisplayRepresentation(title: "Toggle Amplifier Power", image: .init(systemName: "power")),
            .cycleDSPPreset: DisplayRepresentation(title: "Cycle DSP Preset", image: .init(systemName: "cpu"))
        ]
    }
}

/// Target DSP preset options for parameterized Siri & Shortcuts automations.
public enum AMRDSPPresetIntentOption: String, AppEnum, Sendable {
    case passthrough
    case hqNos
    case dsd128
    case dsd256
    case dsd512
    case cycle

    public static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "AMR DSP Preset")
    }

    public static var caseDisplayRepresentations: [AMRDSPPresetIntentOption: DisplayRepresentation] {
        [
            .passthrough: DisplayRepresentation(title: "Bit-Perfect Passthrough", image: .init(systemName: "checkmark.seal")),
            .hqNos: DisplayRepresentation(title: "HQ NOS PCM Oversampling", image: .init(systemName: "waveform.path.ecg")),
            .dsd128: DisplayRepresentation(title: "SDM DSD128", image: .init(systemName: "cpu")),
            .dsd256: DisplayRepresentation(title: "SDM DSD256", image: .init(systemName: "cpu")),
            .dsd512: DisplayRepresentation(title: "SDM DSD512", image: .init(systemName: "cpu")),
            .cycle: DisplayRepresentation(title: "Next Preset (Cycle)", image: .init(systemName: "arrow.trianglehead.2.clockwise"))
        ]
    }
}

/// Bridges `LiveActivityIntent` and `AppIntent` invocations executed in the host app process to `AMRSessionStore`.
@MainActor
public final class AMRPlaybackIntentDispatcher {
    public static let shared = AMRPlaybackIntentDispatcher()

    private weak var sessionStore: AMRSessionStore?
    public var onAfterCommandExecuted: (@MainActor (AMRSessionStore) async -> Void)?

    private init() {}

    public func bind(to session: AMRSessionStore) {
        self.sessionStore = session
    }

    public func execute(_ command: AMRPlaybackIntentCommand) async {
        guard let sessionStore else { return }
        await sessionStore.executeBackgroundIntentCommand(command)
        await onAfterCommandExecuted?(sessionStore)
    }

    public func setAmpPower(poweredOn: Bool) async {
        guard let sessionStore else { return }
        await sessionStore.executeSetAmpPowerIntent(poweredOn: poweredOn)
        await onAfterCommandExecuted?(sessionStore)
    }

    public func setVolume(_ volume: Int) async {
        guard let sessionStore else { return }
        await sessionStore.executeSetVolumeIntent(volume: volume)
        await onAfterCommandExecuted?(sessionStore)
    }

    public func selectDSPPreset(_ option: AMRDSPPresetIntentOption) async {
        guard let sessionStore else { return }
        await sessionStore.executeSelectDSPPresetIntent(option: option)
        await onAfterCommandExecuted?(sessionStore)
    }

    public func playPlaylist(named name: String) async {
        guard let sessionStore else { return }
        await sessionStore.executePlayPlaylistIntent(named: name)
        await onAfterCommandExecuted?(sessionStore)
    }
}

#if os(watchOS)
public typealias AMRPlatformPlaybackIntent = AppIntent
#else
public typealias AMRPlatformPlaybackIntent = LiveActivityIntent
#endif

/// Interactive `LiveActivityIntent` / `AppIntent` allowing 1-tap controls on Lock Screen,
/// Dynamic Island, Control Center, Apple Watch & Siri.
public struct AMRPlaybackCommandIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Control AMR Playback" }
    public static var description: IntentDescription {
        IntentDescription("Controls playback, personal station, amplifier, or DSP modes on your connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    @Parameter(title: "Command")
    public var command: AMRPlaybackIntentCommand

    public init() {
        self.command = .playPause
    }

    public init(command: AMRPlaybackIntentCommand) {
        self.command = command
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(command)
        return .result()
    }
}

// MARK: - Zero-Parameter Intents (Control Center, Widgets, Action Button & Siri)

public struct AMRPlayMyStationIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Play My Station on AMR" }
    public static var description: IntentDescription {
        IntentDescription("Starts your personal radio station on the connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.playPersonalStation)
        return .result()
    }
}

public struct AMRTogglePlayPauseIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Play or Pause AMR" }
    public static var description: IntentDescription {
        IntentDescription("Toggles bit-perfect playback on the connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.playPause)
        return .result()
    }
}

public struct AMRNextTrackIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Skip to Next Track on AMR" }
    public static var description: IntentDescription {
        IntentDescription("Skips to the next track in your AMR queue.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.nextTrack)
        return .result()
    }
}

public struct AMRToggleLateNightIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Toggle AMR Late Night Mode" }
    public static var description: IntentDescription {
        IntentDescription("Toggles Late Night Dynamic Range Compression (DRC) on your connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.toggleLateNightDRC)
        return .result()
    }
}

public struct AMRToggleVoiceDuckingIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Toggle AMR Audio Ducking (-80%)" }
    public static var description: IntentDescription {
        IntentDescription("Temporarily reduces output volume by 80% on your connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.toggleVoiceDucking)
        return .result()
    }
}

public struct AMRToggleStopAfterTrackIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Stop AMR After Current Track" }
    public static var description: IntentDescription {
        IntentDescription("Arms or cancels Stop After Current Track on your connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.toggleStopAfterCurrent)
        return .result()
    }
}

public struct AMRToggleAmpPowerIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Toggle AMR Amplifier Power" }
    public static var description: IntentDescription {
        IntentDescription("Toggles external TCP amplifier Power/Standby on your connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.toggleAmpPower)
        return .result()
    }
}

public struct AMRCycleDSPPresetIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Cycle AMR DSP Preset" }
    public static var description: IntentDescription {
        IntentDescription("Cycles between available 64-bit DSP presets on your connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.cycleDSPPreset)
        return .result()
    }
}

// MARK: - Parameterized Shortcuts & Automations Intents

public struct AMRSetAmpPowerIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Set AMR Amplifier Power" }
    public static var description: IntentDescription {
        IntentDescription("Turns your external TCP amplifier On or into Standby via AMR.")
    }
    public static var openAppWhenRun: Bool { false }

    @Parameter(title: "Power On", default: true)
    public var poweredOn: Bool

    public init() {
        self.poweredOn = true
    }

    public init(poweredOn: Bool) {
        self.poweredOn = poweredOn
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.setAmpPower(poweredOn: poweredOn)
        return .result()
    }
}

public struct AMRSetVolumeIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Set AMR Volume" }
    public static var description: IntentDescription {
        IntentDescription("Sets output or external amplifier volume (0–100%) on your connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    @Parameter(title: "Volume (%)", default: 30, inclusiveRange: (0, 100))
    public var volume: Int

    public init() {
        self.volume = 30
    }

    public init(volume: Int) {
        self.volume = volume
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.setVolume(volume)
        return .result()
    }
}

public struct AMRSelectDSPPresetIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Select AMR DSP Preset" }
    public static var description: IntentDescription {
        IntentDescription("Switches the 64-bit DSP / SDM preset on your connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    @Parameter(title: "DSP Preset", default: .passthrough)
    public var preset: AMRDSPPresetIntentOption

    public init() {
        self.preset = .passthrough
    }

    public init(preset: AMRDSPPresetIntentOption) {
        self.preset = preset
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.selectDSPPreset(preset)
        return .result()
    }
}

public struct AMRPlayPlaylistIntent: AMRPlatformPlaybackIntent {
    public static var title: LocalizedStringResource { "Play Playlist on AMR" }
    public static var description: IntentDescription {
        IntentDescription("Finds and plays a synced playlist by name on your connected AMR audio server.")
    }
    public static var openAppWhenRun: Bool { false }

    @Parameter(title: "Playlist Name")
    public var playlistName: String

    public init() {
        self.playlistName = ""
    }

    public init(playlistName: String) {
        self.playlistName = playlistName
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.playPlaylist(named: playlistName)
        return .result()
    }
}

public struct AMRKitAppIntentsPackage: AppIntentsPackage {
    public init() {}
}
