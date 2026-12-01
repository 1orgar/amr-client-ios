import AppIntents
import Foundation

/// Remote transport actions triggered from iOS Lock Screen Live Activity & Dynamic Island buttons.
public enum AMRPlaybackIntentCommand: String, AppEnum, Sendable {
    case playPause
    case nextTrack
    case previousTrack
    case toggleFavorite

    public static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Playback Action")
    }

    public static var caseDisplayRepresentations: [AMRPlaybackIntentCommand: DisplayRepresentation] {
        [
            .playPause: DisplayRepresentation(title: "Play / Pause"),
            .nextTrack: DisplayRepresentation(title: "Next Track"),
            .previousTrack: DisplayRepresentation(title: "Previous Track"),
            .toggleFavorite: DisplayRepresentation(title: "Favorite")
        ]
    }
}

/// Bridges `LiveActivityIntent` invocations executed in the host app process to `AMRSessionStore`.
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
        }
    }
}

/// Interactive `LiveActivityIntent` allowing 1-tap Play/Pause/Prev/Next/Favorite directly on Lock Screen & Dynamic Island.
public struct AMRPlaybackCommandIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource { "Control AMR Playback" }
    public static var description: IntentDescription { IntentDescription("Controls playback on your connected Mac running Audio & Music Remote.") }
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

public struct AMRKitAppIntentsPackage: AppIntentsPackage {
    public init() {}
}
