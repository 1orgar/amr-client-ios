import AMRKit
import AppIntents
import Foundation

/// Registers Siri voice phrases, Spotlight actions, and Shortcuts automations for AMR Client.
public struct AMRAppShortcutsProvider: AppShortcutsProvider {
    public static var shortcutTileColor: ShortcutTileColor { .pink }

    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AMRTogglePlayPauseIntent(),
            phrases: [
                "Play or pause \(.applicationName)",
                "Toggle playback in \(.applicationName)"
            ],
            shortTitle: "Play / Pause",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: AMRPlayMyStationIntent(),
            phrases: [
                "Play my station in \(.applicationName)",
                "Start personal radio on \(.applicationName)"
            ],
            shortTitle: "My Station",
            systemImageName: "dot.radiowaves.left.and.right"
        )
        AppShortcut(
            intent: AMRNextTrackIntent(),
            phrases: [
                "Skip track in \(.applicationName)",
                "Next song on \(.applicationName)"
            ],
            shortTitle: "Next Track",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: AMRToggleLateNightIntent(),
            phrases: [
                "Toggle Late Night mode in \(.applicationName)",
                "Night mode on \(.applicationName)"
            ],
            shortTitle: "Late Night DRC",
            systemImageName: "moon.stars.fill"
        )
        AppShortcut(
            intent: AMRToggleVoiceDuckingIntent(),
            phrases: [
                "Mute or duck audio in \(.applicationName)",
                "Lower volume in \(.applicationName)"
            ],
            shortTitle: "Voice Ducking",
            systemImageName: "speaker.wave.1.fill"
        )
        AppShortcut(
            intent: AMRToggleStopAfterTrackIntent(),
            phrases: [
                "Stop after this track in \(.applicationName)"
            ],
            shortTitle: "Stop After Track",
            systemImageName: "stop.circle.fill"
        )
        AppShortcut(
            intent: AMRToggleAmpPowerIntent(),
            phrases: [
                "Toggle amplifier power in \(.applicationName)"
            ],
            shortTitle: "Amplifier Power",
            systemImageName: "power"
        )
        AppShortcut(
            intent: AMRCycleDSPPresetIntent(),
            phrases: [
                "Switch DSP preset in \(.applicationName)"
            ],
            shortTitle: "Cycle DSP",
            systemImageName: "cpu"
        )
    }
}
