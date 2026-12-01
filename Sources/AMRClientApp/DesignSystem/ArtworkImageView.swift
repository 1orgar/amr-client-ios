import AMRKit
import SwiftUI
import UIKit

/// Asynchronous artwork loader backed by `ArtworkCacheManager` with zero-latency support
/// for bundled station covers and smooth fallback placeholders.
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
        .task(id: artworkPath) {
            await loadArtwork()
        }
    }

    private func loadArtwork() async {
        guard let artworkPath, !artworkPath.isEmpty else {
            uiImage = nil
            bundledAssetName = nil
            return
        }

        if let immediateAsset = ArtworkCacheManager.bundledAssetName(for: artworkPath) {
            bundledAssetName = immediateAsset
            uiImage = nil
            return
        }

        do {
            let resolved = try await ArtworkCacheManager.shared.resolveArtwork(
                for: artworkPath,
                transport: transport
            )
            if Task.isCancelled { return }
            switch resolved {
            case .bundledAsset(let name):
                bundledAssetName = name
                uiImage = nil
            case .imageData(let data):
                bundledAssetName = nil
                uiImage = UIImage(data: data)
            }
        } catch {
            if !Task.isCancelled {
                bundledAssetName = nil
                uiImage = nil
            }
        }
    }
}
