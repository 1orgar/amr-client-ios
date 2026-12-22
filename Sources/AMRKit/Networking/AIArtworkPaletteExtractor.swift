import CoreGraphics
import Foundation
import ImageIO
#if canImport(Vision) && canImport(CoreVideo) && !os(watchOS)
import CoreVideo
@preconcurrency import Vision
#endif

/// On-device Apple Vision AI (`VNGenerateAttentionBasedSaliencyImageRequest`) cover art analyzer.
/// Extracts 4 distinct, OLED-tuned RGB colors weighted by neural attention saliency so dynamic
/// ambient gradients track the focal artwork across Live and Demo sessions.
public actor AIArtworkPaletteExtractor {
    public static let shared = AIArtworkPaletteExtractor()

    private var cache: [String: [[Int]]] = [:]
    private var cacheOrder: [String] = []
    private let maxCacheEntries = 64

    public init() {}

    /// Extracts 4 `[R, G, B]` colors from encoded artwork bytes using Apple Vision saliency.
    public func extractAmbientRGB(from imageData: Data, cacheKey: String? = nil) async -> [[Int]] {
        if let cacheKey, let hit = cache[cacheKey] {
            return hit
        }
        guard !imageData.isEmpty, imageData.count <= 16 * 1024 * 1024 else {
            return []
        }

        let colors = await Task.detached(priority: .userInitiated) {
            Self.decodeAndExtract(from: imageData)
        }.value

        if let cacheKey, !colors.isEmpty {
            storeCache(colors, for: cacheKey)
        }
        return colors
    }

    /// Extracts 4 `[R, G, B]` colors directly from an in-memory `CGImage` (e.g., bundled station art).
    public func extractAmbientRGB(from cgImage: CGImage, cacheKey: String? = nil) async -> [[Int]] {
        if let cacheKey, let hit = cache[cacheKey] {
            return hit
        }

        let colors = await Task.detached(priority: .userInitiated) {
            Self.extractFromCGImage(cgImage)
        }.value

        if let cacheKey, !colors.isEmpty {
            storeCache(colors, for: cacheKey)
        }
        return colors
    }

    private func storeCache(_ colors: [[Int]], for key: String) {
        if cache[key] == nil {
            cacheOrder.append(key)
        }
        cache[key] = colors
        while cacheOrder.count > maxCacheEntries {
            let evicted = cacheOrder.removeFirst()
            cache.removeValue(forKey: evicted)
        }
    }

    // MARK: - Vision Saliency & Perceptual Clustering

    private nonisolated static func decodeAndExtract(from data: Data) -> [[Int]] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return []
        }
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            let width = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
            let height = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
            if width > 16_384 || height > 16_384 {
                return []
            }
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 256
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return []
        }
        return extractFromCGImage(cgImage)
    }

    private nonisolated static func extractFromCGImage(_ cgImage: CGImage) -> [[Int]] {
        guard cgImage.width > 0, cgImage.height > 0 else {
            return []
        }

        let gridSize = 64
        var pixelData = [UInt8](repeating: 0, count: gridSize * gridSize * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixelData,
            width: gridSize,
            height: gridSize,
            bitsPerComponent: 8,
            bytesPerRow: gridSize * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return []
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: gridSize, height: gridSize))

        var saliencyGrid = [Float](repeating: 0.0, count: gridSize * gridSize)
        let usedVision = populateVisionSaliency(from: ctx.makeImage() ?? cgImage, gridSize: gridSize, into: &saliencyGrid)

        struct ColorBucket {
            var rSum: Double = 0
            var gSum: Double = 0
            var bSum: Double = 0
            var weightSum: Double = 0
        }

        // 12 chromatic hue sectors + 2 warm/cool midtone buckets
        var buckets = [ColorBucket](repeating: ColorBucket(), count: 14)
        var fallbackR = 0.0
        var fallbackG = 0.0
        var fallbackB = 0.0
        var fallbackW = 0.0

        for gy in 0..<gridSize {
            for gx in 0..<gridSize {
                let idx = (gy * gridSize + gx) * 4
                let r = Double(pixelData[idx])
                let g = Double(pixelData[idx + 1])
                let b = Double(pixelData[idx + 2])
                let a = Double(pixelData[idx + 3])
                if a < 128 { continue }

                let maxC = max(r, g, b)
                let minC = min(r, g, b)
                let delta = maxC - minC
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let sat = maxC > 0 ? (delta / maxC) : 0.0
                let sal = Double(saliencyGrid[gy * gridSize + gx])

                let baseW = 1.0 + sal * 6.0
                fallbackR += r * baseW
                fallbackG += g * baseW
                fallbackB += b * baseW
                fallbackW += baseW

                if lum < 16.0 || lum > 246.0 { continue }

                let cx = abs(Double(gx) / Double(gridSize - 1) - 0.5) * 2.0
                let cy = abs(Double(gy) / Double(gridSize - 1) - 0.5) * 2.0
                let centerFactor = max(0.4, 1.15 - 0.35 * (cx * cx + cy * cy))
                let salFactor = usedVision ? (1.0 + sal * 8.5) : centerFactor
                let satFactor = 0.15 + pow(sat, 1.25) * 3.2
                let lumWindow = (lum > 35.0 && lum < 225.0) ? 1.2 : 0.65
                let weight = salFactor * satFactor * lumWindow

                let bucketIdx: Int
                if sat < 0.12 {
                    bucketIdx = (r >= b) ? 12 : 13
                } else {
                    var hue = 0.0
                    if delta > 0.0001 {
                        if maxC == r {
                            hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
                        } else if maxC == g {
                            hue = ((b - r) / delta) + 2.0
                        } else {
                            hue = ((r - g) / delta) + 4.0
                        }
                        hue *= 60.0
                        if hue < 0 { hue += 360.0 }
                    }
                    bucketIdx = min(11, max(0, Int(hue / 30.0)))
                }

                buckets[bucketIdx].rSum += r * weight
                buckets[bucketIdx].gSum += g * weight
                buckets[bucketIdx].bSum += b * weight
                buckets[bucketIdx].weightSum += weight
            }
        }

        struct RankedColor {
            let r: Int
            let g: Int
            let b: Int
            let weight: Double
        }

        var ranked: [RankedColor] = []
        for bucket in buckets where bucket.weightSum > 0.01 {
            let avgR = bucket.rSum / bucket.weightSum
            let avgG = bucket.gSum / bucket.weightSum
            let avgB = bucket.bSum / bucket.weightSum
            let (vr, vg, vb) = enhanceAmbientColor(r: avgR, g: avgG, b: avgB)
            ranked.append(RankedColor(r: vr, g: vg, b: vb, weight: bucket.weightSum))
        }
        ranked.sort { $0.weight > $1.weight }

        var ambientRGB: [[Int]] = []
        for candidate in ranked {
            let isDistinct = ambientRGB.allSatisfy { existing in
                let dr = Double(existing[0] - candidate.r)
                let dg = Double(existing[1] - candidate.g)
                let db = Double(existing[2] - candidate.b)
                return sqrt(dr * dr + dg * dg + db * db) >= 36.0
            }
            if isDistinct {
                ambientRGB.append([candidate.r, candidate.g, candidate.b])
                if ambientRGB.count == 4 { break }
            }
        }

        if ambientRGB.isEmpty {
            let mr = fallbackW > 0 ? Int((fallbackR / fallbackW).rounded()) : 42
            let mg = fallbackW > 0 ? Int((fallbackG / fallbackW).rounded()) : 38
            let mb = fallbackW > 0 ? Int((fallbackB / fallbackW).rounded()) : 62
            let (er, eg, eb) = enhanceAmbientColor(r: Double(mr), g: Double(mg), b: Double(mb))
            ambientRGB.append([er, eg, eb])
        }

        while ambientRGB.count < 4 {
            let base = ambientRGB[ambientRGB.count - 1]
            let scale = (ambientRGB.count % 2 == 1) ? 0.78 : 1.18
            ambientRGB.append([
                max(18, min(242, Int((Double(base[0]) * scale).rounded()))),
                max(18, min(242, Int((Double(base[1]) * scale).rounded()))),
                max(18, min(242, Int((Double(base[2]) * scale).rounded())))
            ])
        }

        return ambientRGB
    }

    private nonisolated static func populateVisionSaliency(
        from cgImage: CGImage,
        gridSize: Int,
        into grid: inout [Float]
    ) -> Bool {
        #if canImport(Vision) && canImport(CoreVideo) && !os(watchOS)
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first as? VNSaliencyImageObservation else {
                return false
            }

            var salientBoxes: [[Double]] = []
            for obj in observation.salientObjects ?? [] {
                let bb = obj.boundingBox
                let topY = max(0.0, min(1.0, 1.0 - bb.origin.y - bb.size.height))
                salientBoxes.append([Double(bb.origin.x), Double(topY), Double(bb.size.width), Double(bb.size.height)])
            }

            let pixelBuffer = observation.pixelBuffer
            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

            let pbWidth = CVPixelBufferGetWidth(pixelBuffer)
            let pbHeight = CVPixelBufferGetHeight(pixelBuffer)
            let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            let pixelFormat = CVPixelBufferGetPixelFormatType(pixelBuffer)
            let basePtr = CVPixelBufferGetBaseAddress(pixelBuffer)
            let floatStride = MemoryLayout<Float>.stride
            let canReadFloatBuffer = pbWidth > 0
                && pbHeight > 0
                && pixelFormat == kCVPixelFormatType_OneComponent32Float
                && bytesPerRow >= pbWidth * floatStride

            for gy in 0..<gridSize {
                let normY = Double(gy) / Double(gridSize - 1)
                let visionY = 1.0 - normY
                let py = pbHeight > 0 ? min(pbHeight - 1, max(0, Int(visionY * Double(pbHeight - 1)))) : 0

                for gx in 0..<gridSize {
                    let normX = Double(gx) / Double(gridSize - 1)
                    let px = pbWidth > 0 ? min(pbWidth - 1, max(0, Int(normX * Double(pbWidth - 1)))) : 0
                    var heat: Float = 0.0

                    if canReadFloatBuffer, let basePtr, (px + 1) * floatStride <= bytesPerRow {
                        let rowPtr = basePtr.advanced(by: py * bytesPerRow).assumingMemoryBound(to: Float.self)
                        let rawVal = rowPtr[px]
                        if rawVal.isFinite {
                            heat = max(0.0, min(1.0, rawVal))
                        }
                    }

                    for box in salientBoxes {
                        if normX >= box[0] && normX <= (box[0] + box[2]) &&
                            normY >= box[1] && normY <= (box[1] + box[3]) {
                            heat = max(heat, 0.75)
                        }
                    }
                    grid[gy * gridSize + gx] = heat
                }
            }
            return true
        } catch {
            return false
        }
        #else
        return false
        #endif
    }

    private nonisolated static func enhanceAmbientColor(r: Double, g: Double, b: Double) -> (Int, Int, Int) {
        let rf = r / 255.0
        let gf = g / 255.0
        let bf = b / 255.0
        let maxC = max(rf, gf, bf)
        let minC = min(rf, gf, bf)
        let avg = (rf + gf + bf) / 3.0
        let boost = (maxC - minC) > 0.08 ? 1.32 : 1.10

        var nr = avg + (rf - avg) * boost
        var ng = avg + (gf - avg) * boost
        var nb = avg + (bf - avg) * boost

        let peak = max(nr, ng, nb)
        if peak < 0.34 && peak > 0.02 {
            let gain = 0.34 / peak
            nr *= gain
            ng *= gain
            nb *= gain
        }

        return (
            max(16, min(244, Int((nr * 255.0).rounded()))),
            max(16, min(244, Int((ng * 255.0).rounded()))),
            max(16, min(244, Int((nb * 255.0).rounded())))
        )
    }
}
