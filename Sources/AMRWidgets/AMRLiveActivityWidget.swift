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
    }
}

struct AMRPlaybackLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AMRPlaybackActivityAttributes.self) { context in
            lockScreenView(context: context)
                .activityBackgroundTint(Color.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    artworkThumbnail(data: context.state.artworkJPEGData, size: 48, cornerRadius: 10, isPlaying: context.state.isPlaying)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.trackTitle)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(context.state.artistName)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(shortRateBadge(context.state.qualityLabel))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        if context.state.duration > 1 {
                            ProgressView(
                                value: min(max(0, context.state.progress), context.state.duration),
                                total: max(1, context.state.duration)
                            )
                            .tint(.white)
                        }

                        HStack(spacing: 0) {
                            Button(intent: AMRPlaybackCommandIntent(command: .toggleFavorite)) {
                                Image(systemName: context.state.isFavorited ? "star.fill" : "star")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(context.state.isFavorited ? .white : .white.opacity(0.62))
                                    .frame(width: 38, height: 34)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button(intent: AMRPlaybackCommandIntent(command: .previousTrack)) {
                                Image(systemName: "backward.end.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 42, height: 34)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button(intent: AMRPlaybackCommandIntent(command: .playPause)) {
                                Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(.black)
                                    .frame(width: 52, height: 36)
                                    .background(Color.white, in: Capsule())
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button(intent: AMRPlaybackCommandIntent(command: .nextTrack)) {
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 42, height: 34)
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Image(systemName: "hifispeaker.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(red: 0.19, green: 0.82, blue: 0.35))
                                .frame(width: 38, height: 34)
                        }
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                artworkThumbnail(data: context.state.artworkJPEGData, size: 23, cornerRadius: 6, isPlaying: context.state.isPlaying)
            } compactTrailing: {
                HStack(spacing: 4) {
                    Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(context.state.isPlaying ? Color(red: 0.19, green: 0.82, blue: 0.35) : .white.opacity(0.65))
                    Text(ultraCompactRate(context.state.qualityLabel))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                }
            } minimal: {
                artworkThumbnail(data: context.state.artworkJPEGData, size: 22, cornerRadius: 11, isPlaying: context.state.isPlaying)
            }
        }
    }

    @ViewBuilder
    private func lockScreenView(context: ActivityViewContext<AMRPlaybackActivityAttributes>) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                artworkThumbnail(data: context.state.artworkJPEGData, size: 52, cornerRadius: 10, isPlaying: context.state.isPlaying)

                VStack(alignment: .leading, spacing: 3) {
                    Text(context.state.trackTitle)
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text("\(context.state.artistName) • \(context.attributes.hostName)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                Text(shortRateBadge(context.state.qualityLabel))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.10), in: Capsule())
            }

            if context.state.duration > 1 {
                GeometryReader { geo in
                    let frac = min(1.0, max(0.0, context.state.progress / max(1.0, context.state.duration)))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.16))
                            .frame(height: 3.5)
                        Capsule()
                            .fill(Color.white)
                            .frame(width: max(4, geo.size.width * frac), height: 3.5)
                    }
                }
                .frame(height: 4)
            }

            HStack(spacing: 0) {
                Button(intent: AMRPlaybackCommandIntent(command: .toggleFavorite)) {
                    Image(systemName: context.state.isFavorited ? "star.fill" : "star")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(context.state.isFavorited ? .white : .white.opacity(0.65))
                        .frame(width: 40, height: 34)
                }
                .buttonStyle(.plain)

                Spacer()

                Button(intent: AMRPlaybackCommandIntent(command: .previousTrack)) {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 34)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer().frame(width: 14)

                Button(intent: AMRPlaybackCommandIntent(command: .playPause)) {
                    Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 56, height: 36)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer().frame(width: 14)

                Button(intent: AMRPlaybackCommandIntent(command: .nextTrack)) {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 34)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Image(systemName: "hifispeaker.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(red: 0.19, green: 0.82, blue: 0.35))
                    .frame(width: 40, height: 34)
            }
        }
        .padding(14)
    }

    @ViewBuilder
    private func artworkThumbnail(data: Data?, size: CGFloat, cornerRadius: CGFloat, isPlaying: Bool) -> some View {
        if let data, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 0.5)
                )
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.83, green: 0.08, blue: 0.26), Color(red: 0.23, green: 0.05, blue: 0.64)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: isPlaying ? "waveform" : "hifispeaker.fill")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
        }
    }

    private func shortRateBadge(_ raw: String) -> String {
        if raw.count <= 14 { return raw }
        return String(raw.prefix(14))
    }

    private func ultraCompactRate(_ raw: String) -> String {
        if raw.contains("192") { return "192k" }
        if raw.contains("176") { return "176k" }
        if raw.contains("96") { return "96k" }
        if raw.contains("88") { return "88k" }
        if raw.contains("48") { return "48k" }
        if raw.contains("44") { return "44k" }
        if raw.uppercased().contains("DSD") { return "DSD" }
        return "HiFi"
    }
}
