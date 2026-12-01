import ActivityKit
import AMRKit
import Foundation

/// Synchronizes `AMRSessionStore` playback state with iOS Lock Screen & Dynamic Island
/// Live Activities (`AMRPlaybackActivityAttributes`) when `preferLockScreenControls` is enabled.
@MainActor
public final class AMRLiveActivityController {
    private struct SyncSignature: Equatable {
        let hostName: String
        let trackId: String
        let trackTitle: String
        let artistName: String
        let qualityLabel: String
        let isPlaying: Bool
        let isFavorited: Bool
    }

    private var currentActivityID: String?
    private var lastSignature: SyncSignature?

    public init() {}

    public func cleanupStaleActivitiesOnLaunch() async {
        for activity in Activity<AMRPlaybackActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        currentActivityID = nil
        lastSignature = nil
    }

    public func sync(with session: AMRSessionStore) async {
        let isConnectedSession: Bool
        switch session.connectionState {
        case .connected, .demo:
            isConnectedSession = true
        default:
            isConnectedSession = false
        }

        let serverAllowsLockScreen = session.deviceAuth?.lockScreenControls ?? true
        guard isConnectedSession,
              session.preferLockScreenControls,
              serverAllowsLockScreen,
              let track = session.playerStatus.track,
              !track.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            await endAllActivities()
            return
        }

        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return
        }

        let hostName = session.activeHostProfile?.displayName ?? "Mac"
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedArtist = artist.isEmpty ? "AMR Client" : artist
        let quality = session.playerStatus.shortQualityPill
        let signature = SyncSignature(
            hostName: hostName,
            trackId: track.id,
            trackTitle: track.name,
            artistName: resolvedArtist,
            qualityLabel: quality,
            isPlaying: session.playerStatus.isPlaying,
            isFavorited: track.favorited
        )

        if signature == lastSignature,
           let currentActivityID,
           Self.isActivityActive(id: currentActivityID) {
            return
        }

        let contentState = AMRPlaybackActivityAttributes.ContentState(
            trackTitle: track.name,
            artistName: resolvedArtist,
            qualityLabel: quality,
            isPlaying: session.playerStatus.isPlaying,
            isFavorited: track.favorited,
            progress: session.playerStatus.position,
            duration: session.playerStatus.duration
        )

        if let currentActivityID,
           await Self.updateActivityIfActive(id: currentActivityID, hostName: hostName, state: contentState) {
            lastSignature = signature
            return
        }

        await endAllActivities()

        do {
            let attributes = AMRPlaybackActivityAttributes(hostName: hostName)
            let content = ActivityContent(state: contentState, staleDate: nil)
            let created = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
            currentActivityID = created.id
            lastSignature = signature
        } catch {
            currentActivityID = nil
            lastSignature = nil
        }
    }

    public func endAllActivities() async {
        lastSignature = nil
        currentActivityID = nil
        for activity in Activity<AMRPlaybackActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    nonisolated private static func isActivityActive(id: String) -> Bool {
        for activity in Activity<AMRPlaybackActivityAttributes>.activities {
            if activity.id == id && activity.activityState == .active {
                return true
            }
        }
        return false
    }

    nonisolated private static func updateActivityIfActive(
        id: String,
        hostName: String,
        state: AMRPlaybackActivityAttributes.ContentState
    ) async -> Bool {
        for activity in Activity<AMRPlaybackActivityAttributes>.activities {
            if activity.id == id && activity.activityState == .active && activity.attributes.hostName == hostName {
                let content = ActivityContent(state: state, staleDate: nil)
                await activity.update(content)
                return true
            }
        }
        return false
    }
}
