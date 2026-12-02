import ActivityKit
import AMRKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct AMRWidgetsIntentsPackage: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] {
        [AMRKitAppIntentsPackage.self]
    }
}

@main
struct AMRWidgetsBundle: WidgetBundle {
    var body: some Widget {
        AMRPlaybackLiveActivity()
        AMRHomeQuickWidget()
        AMRPlayPauseControlWidget()
        AMRMyStationControlWidget()
        AMRLateNightControlWidget()
    }
}

/// Native iOS 26+ Liquid Glass Lock Screen Media Player & Dynamic Island Live Activity.
/// Uses translucent refractive Lock Screen platter tinting (`activityBackgroundTint` at low alpha)
/// and Apple Now Playing layout hierarchy (crisp cover art, live scrubber + timestamps + centered Lossless badge,
/// and borderless luminous white SF Symbol transport controls).
struct AMRPlaybackLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AMRPlaybackActivityAttributes.self) { context in
            lockScreenLiquidGlassPlayer(context: context)
                .activityBackgroundTint(liquidGlassPlatterTint(for: context.state.tintRGB))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    artworkThumbnail(
                        data: context.state.artworkJPEGData,
                        size: 50,
                        cornerRadius: 12,
                        isPlaying: context.state.isPlaying
                    )
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.trackTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(subtitleText(for: context.state))
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(.white.opacity(0.64))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: "waveform")
                        .font(.system(size: 16, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.white.opacity(context.state.isPlaying ? 0.86 : 0.45))
                        .padding(.trailing, 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        scrubberAndTimestampsRow(state: context.state, compact: true)
                        transportControlsRow(state: context.state, compact: true)
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                artworkThumbnail(
                    data: context.state.artworkJPEGData,
                    size: 24,
                    cornerRadius: 6,
                    isPlaying: context.state.isPlaying
                )
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white.opacity(context.state.isPlaying ? 0.90 : 0.58))
            } minimal: {
                artworkThumbnail(
                    data: context.state.artworkJPEGData,
                    size: 22,
                    cornerRadius: 11,
                    isPlaying: context.state.isPlaying
                )
            }
        }
    }

    // MARK: - Lock Screen Liquid Glass Now Playing Platter

    @ViewBuilder
    private func lockScreenLiquidGlassPlayer(context: ActivityViewContext<AMRPlaybackActivityAttributes>) -> some View {
        VStack(spacing: 13) {
            // 1. Header: Album Cover + Track / Artist + Subtle Waveform Indicator
            HStack(spacing: 13) {
                artworkThumbnail(
                    data: context.state.artworkJPEGData,
                    size: 54,
                    cornerRadius: 12,
                    isPlaying: context.state.isPlaying
                )

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(context.state.trackTitle)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleText(for: context.state))
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Image(systemName: "waveform")
                    .font(.system(size: 16.5, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white.opacity(context.state.isPlaying ? 0.84 : 0.42))
            }

            // 2. Live Scrubber Bar + Elapsed / Centered Lossless Badge / Remaining
            scrubberAndTimestampsRow(state: context.state, compact: false)

            // 3. Native iOS Lock Screen Transport Controls (borderless white SF Symbols)
            transportControlsRow(state: context.state, compact: false)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
    }

    // MARK: - Scrubber & Timestamps

    @ViewBuilder
    private func scrubberAndTimestampsRow(
        state: AMRPlaybackActivityAttributes.ContentState,
        compact: Bool
    ) -> some View {
        let total = max(0, state.duration)
        let clampedPos = min(max(0, state.progress), max(1, total))
        let showsHours = total >= 3600

        VStack(spacing: 5) {
            if total > 1 {
                if state.isPlaying,
                   let start = state.playbackStartDate,
                   let end = state.playbackEndDate,
                   end > start {
                    ProgressView(
                        timerInterval: start...end,
                        countsDown: false,
                        label: { EmptyView() },
                        currentValueLabel: { EmptyView() }
                    )
                    .progressViewStyle(.linear)
                    .tint(.white.opacity(0.88))
                } else {
                    ProgressView(value: clampedPos, total: max(1, total))
                        .progressViewStyle(.linear)
                        .tint(.white.opacity(0.82))
                }

                HStack(spacing: 6) {
                    if state.isPlaying,
                       let start = state.playbackStartDate,
                       let end = state.playbackEndDate,
                       end > start {
                        Text(timerInterval: start...end, pauseTime: nil, countsDown: false, showsHours: showsHours)
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.54))
                            .frame(width: 48, alignment: .leading)
                    } else {
                        Text(formatClock(clampedPos))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.54))
                            .frame(width: 48, alignment: .leading)
                    }

                    Spacer(minLength: 4)

                    losslessQualityPill(state.qualityLabel)

                    Spacer(minLength: 4)

                    if state.isPlaying,
                       let start = state.playbackStartDate,
                       let end = state.playbackEndDate,
                       end > start {
                        Text("-\(timerInterval: start...end, pauseTime: nil, countsDown: true, showsHours: showsHours)")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(.white.opacity(0.54))
                            .frame(width: 54, alignment: .trailing)
                    } else {
                        Text("-\(formatClock(max(0, total - clampedPos)))")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.54))
                            .frame(width: 54, alignment: .trailing)
                    }
                }
            } else {
                HStack {
                    Text("LIVE")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(.white.opacity(0.58))
                    Spacer()
                    losslessQualityPill(state.qualityLabel)
                }
            }
        }
        .padding(.top, compact ? 0 : 1)
    }

    // MARK: - Transport Controls (1:1 Native iOS Lock Screen Media Player)

    @ViewBuilder
    private func transportControlsRow(
        state: AMRPlaybackActivityAttributes.ContentState,
        compact: Bool
    ) -> some View {
        HStack(spacing: 0) {
            Button(intent: AMRPlaybackCommandIntent(command: .toggleFavorite)) {
                Image(systemName: state.isFavorited ? "star.fill" : "star")
                    .font(.system(size: compact ? 17.5 : 19, weight: .medium))
                    .foregroundStyle(.white.opacity(state.isFavorited ? 0.96 : 0.58))
                    .frame(width: 40, height: compact ? 34 : 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            Button(intent: AMRPlaybackCommandIntent(command: .previousTrack)) {
                Image(systemName: "backward.fill")
                    .font(.system(size: compact ? 21 : 23, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .frame(width: 48, height: compact ? 34 : 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer().frame(width: compact ? 18 : 24)

            Button(intent: AMRPlaybackCommandIntent(command: .playPause)) {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: compact ? 27 : 30, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: compact ? 36 : 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer().frame(width: compact ? 18 : 24)

            Button(intent: AMRPlaybackCommandIntent(command: .nextTrack)) {
                Image(systemName: "forward.fill")
                    .font(.system(size: compact ? 21 : 23, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .frame(width: 48, height: compact ? 34 : 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            Image(systemName: "airplayaudio")
                .font(.system(size: compact ? 17 : 18.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.58))
                .frame(width: 40, height: compact ? 34 : 38)
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func artworkThumbnail(data: Data?, size: CGFloat, cornerRadius: CGFloat, isPlaying: Bool) -> some View {
        if let data, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6)
                )
                .shadow(color: .black.opacity(size > 30 ? 0.28 : 0.0), radius: 7, y: 3)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.white.opacity(0.14))
                Image(systemName: isPlaying ? "music.note" : "pause.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
            }
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
            )
        }
    }

    @ViewBuilder
    private func losslessQualityPill(_ raw: String) -> some View {
        let label = appleStyleQualityLabel(raw)
        if !label.isEmpty {
            HStack(spacing: 3.5) {
                Image(systemName: "waveform")
                    .font(.system(size: 8.5, weight: .semibold))
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.60))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.white.opacity(0.08), in: Capsule())
        }
    }

    private func subtitleText(for state: AMRPlaybackActivityAttributes.ContentState) -> String {
        let artist = state.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let album = state.albumName.trimmingCharacters(in: .whitespacesAndNewlines)
        if album.isEmpty || album.caseInsensitiveCompare(state.trackTitle) == .orderedSame {
            return artist
        }
        return "\(artist) — \(album)"
    }

    private func appleStyleQualityLabel(_ raw: String) -> String {
        let upper = raw.uppercased()
        if upper.contains("DSD") {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if upper.contains("ALAC") {
            let suffix = raw.replacingOccurrences(of: "ALAC", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if suffix.contains("192") || suffix.contains("176") || suffix.contains("96") || suffix.contains("88") {
                return suffix.isEmpty ? "Hi-Res Lossless" : "Hi-Res \(suffix)"
            }
            return suffix.isEmpty ? "Lossless" : "Lossless \(suffix)"
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func liquidGlassPlatterTint(for rgb: [Int]?) -> Color {
        guard let rgb, rgb.count >= 3 else {
            // Subtle smoked frosted glass so white text stays crisp over bright wallpapers
            // while letting Lock Screen wallpaper blur & Liquid Glass refraction shine through.
            return Color(red: 0.08, green: 0.08, blue: 0.11).opacity(0.26)
        }
        // Darken vibrant cover hue into smoked Liquid Glass wash (~26% opacity)
        let r = (Double(max(0, min(255, rgb[0]))) / 255.0) * 0.42
        let g = (Double(max(0, min(255, rgb[1]))) / 255.0) * 0.42
        let b = (Double(max(0, min(255, rgb[2]))) / 255.0) * 0.42
        return Color(red: r, green: g, blue: b).opacity(0.28)
    }

    private func formatClock(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }
}
