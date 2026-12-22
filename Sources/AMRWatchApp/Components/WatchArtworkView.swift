import AMRKit
import ImageIO
import SwiftUI
import UIKit

/// Lightweight decoded `UIImage` cache tuned for Apple Watch memory limits.
private final class WatchDecodedArtworkCache: @unchecked Sendable {
    static let shared = WatchDecodedArtworkCache()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 48
        cache.totalCostLimit = 12 * 1024 * 1024
    }

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage, forKey key: String) {
        let cost = Int(image.size.width * image.scale * image.size.height * image.scale * 4)
        cache.setObject(image, forKey: key as NSString, cost: max(1024, cost))
    }

    static func decodeThumbnail(data: Data, maxPixelSize: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let source = CGImageSourceCreateWithData(data as CFData, nil),
               let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return UIImage(cgImage: cgThumb)
            }
            return UIImage(data: data)
        }.value
    }
}

/// Asynchronous cover artwork renderer for Apple Watch backed by `ArtworkCacheManager`.
struct WatchArtworkView: View {
    let artworkPath: String?
    let transport: (any AMRTransportProtocol)?
    var cornerRadius: CGFloat = 10
    var fallbackSymbol: String = "music.note"
    var maxPixelSize: Int = 220
    var trackSignature: String? = nil

    @State private var uiImage: UIImage?
    @State private var bundledAssetName: String?
    @State private var loadedTrackSignature: String?

    private var transportScopeKey: String {
        guard let transport else { return "none" }
        return String(UInt(bitPattern: ObjectIdentifier(transport)))
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.white.opacity(0.10))

            if let uiImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else if let bundledAssetName {
                Image(bundledAssetName)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: "\(transportScopeKey)|\(artworkPath ?? "")") {
            await loadArtwork()
        }
    }

    private func loadArtwork() async {
        let path = artworkPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sig = trackSignature?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isSameTrackUpgrade = !sig.isEmpty && sig == loadedTrackSignature && (uiImage != nil || bundledAssetName != nil)

        guard !path.isEmpty else {
            if !isSameTrackUpgrade {
                uiImage = nil
                bundledAssetName = nil
                loadedTrackSignature = nil
            }
            return
        }

        let isRelativePath = !path.lowercased().hasPrefix("http://")
            && !path.lowercased().hasPrefix("https://")
            && !path.lowercased().hasPrefix("data:")
        let cacheKey = isRelativePath
            ? "\(transportScopeKey)|\(path)#\(maxPixelSize)"
            : "\(path)#\(maxPixelSize)"
        if let cached = WatchDecodedArtworkCache.shared.image(forKey: cacheKey) {
            uiImage = cached
            bundledAssetName = nil
            loadedTrackSignature = sig.isEmpty ? nil : sig
            return
        }

        if !isSameTrackUpgrade {
            uiImage = nil
            bundledAssetName = nil
        }

        guard let resolved = try? await ArtworkCacheManager.shared.resolveArtwork(for: path, transport: transport) else {
            if !Task.isCancelled && !isSameTrackUpgrade {
                uiImage = nil
                bundledAssetName = nil
                loadedTrackSignature = nil
            }
            return
        }
        if Task.isCancelled { return }

        switch resolved {
        case .bundledAsset(let name):
            bundledAssetName = name
            uiImage = nil
            loadedTrackSignature = sig.isEmpty ? nil : sig
        case .imageData(let data):
            if let decoded = await WatchDecodedArtworkCache.decodeThumbnail(data: data, maxPixelSize: maxPixelSize),
               !Task.isCancelled {
                WatchDecodedArtworkCache.shared.store(decoded, forKey: cacheKey)
                uiImage = decoded
                bundledAssetName = nil
                loadedTrackSignature = sig.isEmpty ? nil : sig
            }
        }
    }
}

/// Subtle OLED-safe dynamic ambient backdrop driven by `AMRSessionStore.ambientRGB`.
struct WatchAmbientBackground: View {
    let ambientRGB: [[Int]]

    private var primaryColor: Color {
        guard let c = ambientRGB.first, c.count >= 3 else {
            return Color(red: 0.22, green: 0.28, blue: 0.56)
        }
        return Color(
            red: Double(c[0]) / 255.0,
            green: Double(c[1]) / 255.0,
            blue: Double(c[2]) / 255.0
        )
    }

    private var secondaryColor: Color {
        guard ambientRGB.count >= 2, ambientRGB[1].count >= 3 else {
            return Color(red: 0.14, green: 0.20, blue: 0.42)
        }
        let c = ambientRGB[1]
        return Color(
            red: Double(c[0]) / 255.0,
            green: Double(c[1]) / 255.0,
            blue: Double(c[2]) / 255.0
        )
    }

    var body: some View {
        ZStack {
            Color.black
            RadialGradient(
                colors: [primaryColor.opacity(0.45), primaryColor.opacity(0.12), Color.clear],
                center: .top,
                startRadius: 6,
                endRadius: 120
            )
            RadialGradient(
                colors: [secondaryColor.opacity(0.28), Color.clear],
                center: .bottomTrailing,
                startRadius: 4,
                endRadius: 95
            )
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.7), value: ambientRGB)
    }
}
