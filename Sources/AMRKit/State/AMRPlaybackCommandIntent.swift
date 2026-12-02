import AppIntents
import Foundation

/// Remote transport & DSP actions triggered from iOS Lock Screen Live Activity,
/// Dynamic Island, Control Center `ControlWidget`s, Action Button, and Siri Shortcuts.
public enum AMRPlaybackIntentCommand: String, AppEnum, Sendable {
    case playPause
    case nextTrack
    case previousTrack
    case toggleFavorite
    case playPersonalStation
    case toggleLateNightDRC
    case toggleVoiceDucking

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
            .toggleVoiceDucking: DisplayRepresentation(title: "Toggle Audio Ducking", image: .init(systemName: "speaker.wave.1.fill"))
        ]
    }
}

/// Bridges `LiveActivityIntent` and `AppIntent` invocations executed in the host app process to `AMRSessionStore`.
@MainActor
public final class AMRPlaybackIntentDispatcher {
    public static let shared = AMRPlaybackIntentDispatcher()

    private weak var sessionStore: AMRSessionStore?

    private init() {}

    public func bind(to session: AMRSessionStore) {
        self.sessionStore = session
    }

    public func execute(_ command: AMRPlaybackIntentCommand) async {
        guard let sessionStore else { return }
        switch command {
        case .playPause:
            await sessionStore.togglePlayPause()
        case .nextTrack:
            await sessionStore.nextTrack()
        case .previousTrack:
            await sessionStore.previousTrack()
        case .toggleFavorite:
            await sessionStore.toggleFavorite()
        case .playPersonalStation:
            await sessionStore.playMyPersonalStation()
        case .toggleLateNightDRC:
            await sessionStore.toggleLateNightDRCQuick()
        case .toggleVoiceDucking:
            await sessionStore.toggleVoiceDucking()
        }
    }
}

/// Interactive `LiveActivityIntent` allowing 1-tap controls on Lock Screen, Dynamic Island, Control Center & Siri.
public struct AMRPlaybackCommandIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource { "Control AMR Playback" }
    public static var description: IntentDescription {
        IntentDescription("Controls playback, personal station, or DSP modes on your connected Mac running Audio & Music Remote.")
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

/// Dedicated zero-parameter Siri / Shortcuts / Control Center intents for 1-tap assignment to Action Button & Control Center.
public struct AMRPlayMyStationIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource { "Play My Station on AMR" }
    public static var description: IntentDescription {
        IntentDescription("Starts your personal Apple Music station on the connected Mac.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.playPersonalStation)
        return .result()
    }
}

public struct AMRTogglePlayPauseIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource { "Play or Pause AMR" }
    public static var description: IntentDescription {
        IntentDescription("Toggles bit-perfect playback on the connected Mac.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.playPause)
        return .result()
    }
}

public struct AMRNextTrackIntent: LiveActivityIntent {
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

public struct AMRToggleLateNightIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource { "Toggle AMR Late Night Mode" }
    public static var description: IntentDescription {
        IntentDescription("Toggles Late Night Dynamic Range Compression (DRC) on your Mac.")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        await AMRPlaybackIntentDispatcher.shared.execute(.toggleLateNightDRC)
        return .result()
    }
}

public struct AMRKitAppIntentsPackage: AppIntentsPackage {
    public init() {}
}
