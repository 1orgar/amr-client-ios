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
    }
}
