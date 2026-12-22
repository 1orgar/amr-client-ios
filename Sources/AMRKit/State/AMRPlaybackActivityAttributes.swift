#if canImport(ActivityKit)
import ActivityKit
import Foundation

/// Live Activity attributes shared between `AMRClientApp` and `AMRWidgets`
/// for Dynamic Island and Lock Screen Liquid Glass now-playing controls.
public struct AMRPlaybackActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var trackTitle: String
        public var artistName: String
        public var albumName: String
        public var qualityLabel: String
        public var isPlaying: Bool
        public var isFavorited: Bool
        public var progress: Double
        public var duration: Double
        public var playbackStartDate: Date?
        public var playbackEndDate: Date?
        public var tintRGB: [Int]?
        public var artworkJPEGData: Data?

        public init(
            trackTitle: String,
            artistName: String,
            albumName: String = "",
            qualityLabel: String,
            isPlaying: Bool,
            isFavorited: Bool = false,
            progress: Double,
            duration: Double,
            playbackStartDate: Date? = nil,
            playbackEndDate: Date? = nil,
            tintRGB: [Int]? = nil,
            artworkJPEGData: Data? = nil
        ) {
            self.trackTitle = trackTitle
            self.artistName = artistName
            self.albumName = albumName
            self.qualityLabel = qualityLabel
            self.isPlaying = isPlaying
            self.isFavorited = isFavorited
            self.progress = progress
            self.duration = duration
            self.playbackStartDate = playbackStartDate
            self.playbackEndDate = playbackEndDate
            self.tintRGB = tintRGB
            self.artworkJPEGData = artworkJPEGData
        }
    }

    public var hostName: String

    public init(hostName: String) {
        self.hostName = hostName
    }
}
#endif
