import Foundation
import ImageIO
#if canImport(WidgetKit)
import WidgetKit
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// Shared lightweight now-playing snapshot persisted for iOS Home Screen Widgets,
/// Control Center controls, and Apple Watch Complications / Smart Stack widgets.
public struct AMRWidgetSnapshot: Codable, Sendable, Equatable {
    public var trackTitle: String
    public var artist: String
    public var album: String
    public var isPlaying: Bool
    public var qualityLabel: String
    public var isHiRes: Bool
    public var isDSD: Bool
    public var isSDMLink: Bool
    public var volume: Int
    public var isExternalAmpActive: Bool
    public var ampPoweredOn: Bool
    public var stopAfterCurrent: Bool
    public var lateNightEnabled: Bool
    public var isDucked: Bool
    public var dspMode: String
    public var dspPresetName: String
    public var hostName: String
    public var artworkSignature: String
    public var updatedAt: Date

    public init(
        trackTitle: String = "",
        artist: String = "",
        album: String = "",
        isPlaying: Bool = false,
        qualityLabel: String = "",
        isHiRes: Bool = false,
        isDSD: Bool = false,
        isSDMLink: Bool = false,
        volume: Int = 50,
        isExternalAmpActive: Bool = false,
        ampPoweredOn: Bool = true,
        stopAfterCurrent: Bool = false,
        lateNightEnabled: Bool = false,
        isDucked: Bool = false,
        dspMode: String = "passthrough",
        dspPresetName: String = "",
        hostName: String = "",
        artworkSignature: String = "",
        updatedAt: Date = Date()
    ) {
        self.trackTitle = trackTitle
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
        self.qualityLabel = qualityLabel
        self.isHiRes = isHiRes
        self.isDSD = isDSD
        self.isSDMLink = isSDMLink
        self.volume = volume
        self.isExternalAmpActive = isExternalAmpActive
        self.ampPoweredOn = ampPoweredOn
        self.stopAfterCurrent = stopAfterCurrent
        self.lateNightEnabled = lateNightEnabled
        self.isDucked = isDucked
        self.dspMode = dspMode
        self.dspPresetName = dspPresetName
        self.hostName = hostName
        self.artworkSignature = artworkSignature
        self.updatedAt = updatedAt
    }

    public var hasTrack: Bool {
        !trackTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Compact badge text tailored for small widgets and Apple Watch complications (e.g. `DSD256`, `24/192`, `ALAC`).
    public var compactFormatBadge: String {
        let trimmed = qualityLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let upper = trimmed.uppercased()
            if upper.contains("DSD512") { return "DSD512" }
            if upper.contains("DSD256") { return "DSD256" }
            if upper.contains("DSD128") { return "DSD128" }
            if upper.contains("DSD64") { return "DSD64" }
            if upper.contains("768") { return "768k" }
            if upper.contains("705") { return "705k" }
            if upper.contains("384") { return "384k" }
            if upper.contains("352") { return "352k" }
            if upper.contains("192") { return "24/192" }
            if upper.contains("176") { return "24/176" }
            if upper.contains("96") { return "24/96" }
            if upper.contains("88") { return "24/88" }
            if upper.contains("48") { return "48k" }
            if upper.contains("44") { return "44.1k" }
            if upper.contains("ALAC") { return "ALAC" }
            if upper.contains("FLAC") { return "FLAC" }
            if upper.contains("LOSSLESS") { return "LOSSLESS" }
            return String(trimmed.prefix(10))
        }
        if isDSD { return "DSD" }
        if isSDMLink { return "SDM" }
        if isHiRes { return "Hi-Res" }
        return "AMR"
    }

    /// Signature excluding `updatedAt` so identical ticks never spam WidgetKit reloads.
    public var dedupSignature: String {
        "\(trackTitle)|\(artist)|\(isPlaying)|\(qualityLabel)|\(volume)|\(isExternalAmpActive)|\(ampPoweredOn)|\(stopAfterCurrent)|\(lateNightEnabled)|\(isDucked)|\(dspMode)|\(dspPresetName)|\(hostName)|\(artworkSignature)"
    }
}

/// Thread-safe App Group store (with seamless fallback to standard container when unsigned/testing)
/// for sharing the latest `AMRWidgetSnapshot` and small cover thumbnail between host apps and Widget extensions.
public enum AMRWidgetSnapshotStore {
    public static let appGroupIdentifier = "group.org.ksholokhov.amr.shared"
    private static let snapshotDefaultsKey = "amr.widget.snapshot.v1"
    private static let artworkFileName = "amr_widget_cover_v1.jpg"

    private static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupIdentifier) ?? .standard
    }

    private static var artworkFileURL: URL? {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            return groupURL.appendingPathComponent(artworkFileName, isDirectory: false)
        }
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            return caches.appendingPathComponent(artworkFileName, isDirectory: false)
        }
        return nil
    }

    public static func save(_ snapshot: AMRWidgetSnapshot, reloadTimelines: Bool = true) {
        guard let encoded = try? JSONEncoder().encode(snapshot) else { return }
        sharedDefaults.set(encoded, forKey: snapshotDefaultsKey)
        if reloadTimelines {
            reloadAllWidgetTimelines()
        }
    }

    public static func load() -> AMRWidgetSnapshot? {
        guard let data = sharedDefaults.data(forKey: snapshotDefaultsKey) else { return nil }
        return try? JSONDecoder().decode(AMRWidgetSnapshot.self, from: data)
    }

    public static func saveArtworkData(_ rawImageData: Data?, reloadTimelines: Bool = true) {
        guard let fileURL = artworkFileURL else { return }
        guard let rawImageData, !rawImageData.isEmpty else {
            try? FileManager.default.removeItem(at: fileURL)
            if reloadTimelines { reloadAllWidgetTimelines() }
            return
        }

        let jpegData = downscaleToWidgetJPEG(data: rawImageData, maxPixelSize: 180) ?? rawImageData
        try? jpegData.write(to: fileURL, options: [.atomic])
        if reloadTimelines {
            reloadAllWidgetTimelines()
        }
    }

    public static func loadArtworkData() -> Data? {
        guard let fileURL = artworkFileURL else { return nil }
        return try? Data(contentsOf: fileURL)
    }

    public static func clear(reloadTimelines: Bool = true) {
        sharedDefaults.removeObject(forKey: snapshotDefaultsKey)
        if let fileURL = artworkFileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
        if reloadTimelines {
            reloadAllWidgetTimelines()
        }
    }

    public static func reloadAllWidgetTimelines() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    private static func downscaleToWidgetJPEG(data: Data, maxPixelSize: Int) -> Data? {
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        let mutableData = NSMutableData()
        #if canImport(UniformTypeIdentifiers)
        let jpegUTI = UTType.jpeg.identifier as CFString
        #else
        let jpegUTI = "public.jpeg" as CFString
        #endif
        guard let destination = CGImageDestinationCreateWithData(mutableData, jpegUTI, 1, nil) else {
            return nil
        }
        let encodeOptions: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.78]
        CGImageDestinationAddImage(destination, cgImage, encodeOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return mutableData as Data
    }
}
