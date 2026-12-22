import ActivityKit
import AMRKit
import Foundation

/// Cleans up any legacy `ActivityKit` Live Activities (`AMRPlaybackActivityAttributes`) so Lock Screen
/// and Dynamic Island media controls are owned exclusively by `AMRRemoteMediaController`
/// (`MPNowPlayingInfoCenter` + `MPRemoteCommandCenter` + `.playback` session, 1:1 with `Music.app`).
@MainActor
public final class AMRLiveActivityController {
    public init() {}

    public func enqueueSync(with session: AMRSessionStore) {
        guard !Activity<AMRPlaybackActivityAttributes>.activities.isEmpty else { return }
        Task { @MainActor [weak self] in
            await self?.endAllActivities()
        }
    }

    public func syncImmediatelyAfterIntent(with session: AMRSessionStore) async {
        guard !Activity<AMRPlaybackActivityAttributes>.activities.isEmpty else { return }
        await endAllActivities()
    }

    public func endAllActivities() async {
        for activity in Activity<AMRPlaybackActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Synchronously flushes Live Activity dismissal IPC during `applicationWillTerminate`.
    public static func terminateAllActivitiesSynchronouslyOnExit() {
        let activities = Activity<AMRPlaybackActivityAttributes>.activities
        guard !activities.isEmpty else { return }

        final class CompletionFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isDone: Bool { lock.withLock { value } }
            func markDone() { lock.withLock { value = true } }
        }

        let flag = CompletionFlag()
        Task.detached(priority: .userInitiated) {
            for activity in activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            flag.markDone()
        }

        let deadline = Date().addingTimeInterval(0.35)
        while !flag.isDone && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }
}
