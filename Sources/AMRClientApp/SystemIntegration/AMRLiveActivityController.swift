import ActivityKit
import AMRKit
import Foundation
import os
import UIKit

/// Synchronizes `AMRSessionStore` playback state with iOS Lock Screen & Dynamic Island
/// Live Activities (`AMRPlaybackActivityAttributes`), serializing all ActivityKit requests
/// so concurrent SwiftUI state changes never race and embedding a `< 2.2 KB` album cover thumbnail.
@MainActor
public final class AMRLiveActivityController {
    private static let logger = Logger(subsystem: "org.ksholokhov.amr.ios", category: "LiveActivity")

    private struct SyncSignature: Equatable {
        let hostName: String
        let trackId: String
        let trackTitle: String
        let artistName: String
        let albumName: String
        let qualityLabel: String
        let isPlaying: Bool
        let isFavorited: Bool
        let hasThumb: Bool
        let progressBucket: Int
    }

    private weak var latestSession: AMRSessionStore?
    private var isProcessing = false
    private var needsResync = false
    private var currentActivityID: String?
    private var lastSignature: SyncSignature?

    private var thumbCacheByPath: [String: Data] = [:]
    private var inFlightThumbPath: String?

    public init() {}

    public func enqueueSync(with session: AMRSessionStore) {
        self.latestSession = session
        if isProcessing {
            needsResync = true
            return
        }
        isProcessing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            repeat {
                self.needsResync = false
                if let activeSession = self.latestSession {
                    await self.performSyncPass(with: activeSession)
                }
            } while self.needsResync
            self.isProcessing = false
        }
    }

    private func performSyncPass(with session: AMRSessionStore) async {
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
            Self.logger.notice("Live Activities are disabled in iOS Settings for AMR Client.")
            return
        }

        let hostName = session.activeHostProfile?.displayName ?? "Studio Mac"
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedArtist = artist.isEmpty ? "Apple Music" : artist
        let album = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
        let quality = session.playerStatus.shortQualityPill
        let artPath = track.artworkUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let thumbData = artPath.isEmpty ? nil : thumbCacheByPath[artPath]

        if !artPath.isEmpty, thumbData == nil, inFlightThumbPath != artPath {
            triggerThumbnailFetch(for: artPath, session: session)
        }

        let safePosition = session.playerStatus.position.isFinite ? max(0, session.playerStatus.position) : 0
        let safeDuration = session.playerStatus.duration.isFinite ? max(0, session.playerStatus.duration) : 0
        let progressBucket = Int((safePosition / 15.0).rounded(.down))
        let signature = SyncSignature(
            hostName: hostName,
            trackId: track.id,
            trackTitle: track.name,
            artistName: resolvedArtist,
            albumName: album,
            qualityLabel: quality,
            isPlaying: session.playerStatus.isPlaying,
            isFavorited: track.favorited,
            hasThumb: thumbData != nil,
            progressBucket: progressBucket
        )

        if signature == lastSignature,
           let currentActivityID,
           Self.isActivityActive(id: currentActivityID) {
            return
        }

        let contentState = AMRPlaybackActivityAttributes.ContentState(
            trackTitle: track.name,
            artistName: resolvedArtist,
            albumName: album,
            qualityLabel: quality,
            isPlaying: session.playerStatus.isPlaying,
            isFavorited: track.favorited,
            progress: safePosition,
            duration: safeDuration,
            artworkJPEGData: thumbData
        )

        // 1. Update existing tracked or adopted active Live Activity in-place
        if let adoptedID = await Self.updateOrAdoptExistingActivity(
            preferredID: currentActivityID,
            hostName: hostName,
            state: contentState
        ) {
            currentActivityID = adoptedID
            lastSignature = signature
            return
        }

        // 2. Clean up any stale activities from other hosts and request a fresh Live Activity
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
            Self.logger.info("Started Live Activity \(created.id, privacy: .public) for \(track.name, privacy: .public)")
        } catch {
            Self.logger.error("Failed to start Live Activity: \(error.localizedDescription, privacy: .public)")
            currentActivityID = nil
            lastSignature = nil
        }
    }

    private func triggerThumbnailFetch(for artPath: String, session: AMRSessionStore) {
        inFlightThumbPath = artPath
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.inFlightThumbPath == artPath {
                    self.inFlightThumbPath = nil
                }
            }

            let sourceImage: UIImage?
            if let bundledName = ArtworkCacheManager.bundledAssetName(for: artPath),
               let bundledImg = UIImage(named: bundledName) {
                sourceImage = bundledImg
            } else if let rawData = await session.resolveRawArtworkData(for: artPath),
                      let decodedImg = UIImage(data: rawData) {
                sourceImage = decodedImg
            } else {
                sourceImage = nil
            }

            guard let sourceImage,
                  let compactJPEG = Self.makeCompactActivityJPEG(from: sourceImage, maxBytes: 2200) else {
                return
            }

            if self.thumbCacheByPath.count >= 40 {
                self.thumbCacheByPath.removeAll()
            }
            self.thumbCacheByPath[artPath] = compactJPEG
            self.enqueueSync(with: session)
        }
    }

    private static func makeCompactActivityJPEG(from image: UIImage, maxBytes: Int) -> Data? {
        let attempts: [(side: CGFloat, quality: CGFloat)] = [
            (64, 0.56),
            (56, 0.48),
            (48, 0.42),
            (40, 0.36)
        ]
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = true

        for attempt in attempts {
            let targetSize = CGSize(width: attempt.side, height: attempt.side)
            let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            let resized = renderer.image { ctx in
                UIColor.black.setFill()
                ctx.fill(CGRect(origin: .zero, size: targetSize))
                image.draw(in: CGRect(origin: .zero, size: targetSize))
            }
            if let data = resized.jpegData(compressionQuality: attempt.quality), data.count <= maxBytes {
                return data
            }
        }
        return nil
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

    nonisolated private static func updateOrAdoptExistingActivity(
        preferredID: String?,
        hostName: String,
        state: AMRPlaybackActivityAttributes.ContentState
    ) async -> String? {
        let activeList = Activity<AMRPlaybackActivityAttributes>.activities.filter { $0.activityState == .active }
        guard let target = activeList.first(where: { $0.id == preferredID && $0.attributes.hostName == hostName })
                ?? activeList.first(where: { $0.attributes.hostName == hostName }) else {
            return nil
        }

        // End any accidental duplicate activities while keeping `target` alive
        for extra in activeList where extra.id != target.id {
            await extra.end(nil, dismissalPolicy: .immediate)
        }

        let content = ActivityContent(state: state, staleDate: nil)
        await target.update(content)
        return target.id
    }
}
