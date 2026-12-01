import AMRKit
import ImageIO
import SwiftUI
import UIKit

/// Decoded, GPU-ready `UIImage` cache eliminating main-thread PNG/JPEG decompression jank during scrolling.
private final class DecodedArtworkImageCache: @unchecked Sendable {
    static let shared = DecodedArtworkImageCache()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 280
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage, forKey key: String) {
        let pixelCost = Int(image.size.width * image.scale * image.size.height * image.scale * 4)
        cache.setObject(image, forKey: key as NSString, cost: max(1024, pixelCost))
    }

    static func decodeOffMainThread(data: Data, maxPixelSize: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let source = CGImageSourceCreateWithData(data as CFData, nil),
               let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                let thumb = UIImage(cgImage: cgThumb)
                return thumb.preparingForDisplay() ?? thumb
            }
            guard let fallback = UIImage(data: data) else { return nil }
            return fallback.preparingForDisplay() ?? fallback
        }.value
    }
}

/// Asynchronous artwork loader backed by `ArtworkCacheManager` and `DecodedArtworkImageCache`
/// with zero-latency support for bundled station covers and smooth fallback placeholders.
public struct ArtworkImageView: View {
    public let artworkPath: String?
    public let transport: (any AMRTransportProtocol)?
    public var cornerRadius: CGFloat
    public var fallbackSymbol: String

    @State private var uiImage: UIImage?
    @State private var bundledAssetName: String?

    public init(
        artworkPath: String?,
        transport: (any AMRTransportProtocol)?,
        cornerRadius: CGFloat = 12,
        fallbackSymbol: String = "music.note"
    ) {
        self.artworkPath = artworkPath
        self.transport = transport
        self.cornerRadius = cornerRadius
        self.fallbackSymbol = fallbackSymbol
    }

    private var targetMaxPixelSize: Int {
        cornerRadius >= 16 ? 960 : 320
    }

    private var taskKey: String {
        let path = artworkPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let mode = (transport?.isDemo == true) ? "demo" : (transport == nil ? "none" : "live")
        return "\(path)#\(targetMaxPixelSize)#\(mode)"
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(OLEDTheme.subtleFill)

            if let bundledAssetName {
                Image(bundledAssetName)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if let uiImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: cornerRadius > 16 ? 42 : 18, weight: .semibold))
                    .foregroundStyle(OLEDTheme.secondaryText)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(OLEDTheme.artworkStroke, lineWidth: 0.6)
        )
        .task(id: taskKey) {
            await loadArtwork()
        }
    }

    private func loadArtwork() async {
        let trimmed = artworkPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            uiImage = nil
            bundledAssetName = nil
            return
        }

        if let immediateAsset = ArtworkCacheManager.bundledAssetName(for: trimmed) {
            bundledAssetName = immediateAsset
            uiImage = nil
            return
        }

        let maxPx = targetMaxPixelSize
        let decodedKey = "\(trimmed)#\(maxPx)"
        if let hit = DecodedArtworkImageCache.shared.image(forKey: decodedKey) {
            bundledAssetName = nil
            uiImage = hit
            return
        }

        // Prevent stale artwork flash when SwiftUI reuses a row for a different track
        bundledAssetName = nil
        uiImage = nil

        do {
            let resolved = try await ArtworkCacheManager.shared.resolveArtwork(
                for: trimmed,
                transport: transport
            )
            if Task.isCancelled { return }
            switch resolved {
            case .bundledAsset(let name):
                bundledAssetName = name
                uiImage = nil
            case .imageData(let data):
                let decoded = await DecodedArtworkImageCache.decodeOffMainThread(data: data, maxPixelSize: maxPx)
                if Task.isCancelled { return }
                if let decoded {
                    DecodedArtworkImageCache.shared.store(decoded, forKey: decodedKey)
                }
                bundledAssetName = nil
                uiImage = decoded
            }
        } catch {
            if !Task.isCancelled {
                bundledAssetName = nil
                uiImage = nil
            }
        }
    }
}
