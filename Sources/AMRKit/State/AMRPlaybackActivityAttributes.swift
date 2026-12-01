import ActivityKit
import Foundation

/// Live Activity attributes shared between `AMRClientApp` and `AMRWidgets`
/// for Dynamic Island and Lock Screen now-playing telemetry & interactive buttons.
public struct AMRPlaybackActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var trackTitle: String
        public var artistName: String
        public var qualityLabel: String
        public var isPlaying: Bool
        public var isFavorited: Bool
        public var progress: Double
        public var duration: Double

        public init(
            trackTitle: String,
            artistName: String,
            qualityLabel: String,
            isPlaying: Bool,
            isFavorited: Bool = false,
            progress: Double,
            duration: Double
        ) {
            self.trackTitle = trackTitle
            self.artistName = artistName
            self.qualityLabel = qualityLabel
            self.isPlaying = isPlaying
            self.isFavorited = isFavorited
            self.progress = progress
            self.duration = duration
        }
    }

    public var hostName: String

    public init(hostName: String) {
        self.hostName = hostName
    }
}
