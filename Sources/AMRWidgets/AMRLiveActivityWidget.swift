import ActivityKit
import AMRKit
import AppIntents
import SwiftUI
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
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Color(red: 1.0, green: 0.24, blue: 0.52))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.trackTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("\(context.state.artistName) • \(context.attributes.hostName)")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    Text(context.state.qualityLabel)
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }

                HStack(spacing: 18) {
                    Button(intent: AMRPlaybackCommandIntent(command: .toggleFavorite)) {
                        Image(systemName: context.state.isFavorited ? "heart.fill" : "heart")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(context.state.isFavorited ? Color(red: 1.0, green: 0.24, blue: 0.52) : .white.opacity(0.75))
                            .frame(width: 34, height: 30)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(intent: AMRPlaybackCommandIntent(command: .previousTrack)) {
                        Image(systemName: "backward.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 32)
                            .background(Color.white.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button(intent: AMRPlaybackCommandIntent(command: .playPause)) {
                        Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.black)
                            .frame(width: 48, height: 34)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button(intent: AMRPlaybackCommandIntent(command: .nextTrack)) {
                        Image(systemName: "forward.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 32)
                            .background(Color.white.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Color.clear.frame(width: 34, height: 30)
                }
            }
            .padding(14)
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                        .foregroundStyle(Color(red: 1.0, green: 0.24, blue: 0.52))
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.trackTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(context.state.artistName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.qualityLabel)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.cyan)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 22) {
                        Button(intent: AMRPlaybackCommandIntent(command: .toggleFavorite)) {
                            Image(systemName: context.state.isFavorited ? "heart.fill" : "heart")
                                .foregroundStyle(context.state.isFavorited ? Color(red: 1.0, green: 0.24, blue: 0.52) : .secondary)
                        }
                        .buttonStyle(.plain)

                        Button(intent: AMRPlaybackCommandIntent(command: .previousTrack)) {
                            Image(systemName: "backward.fill")
                        }
                        .buttonStyle(.plain)

                        Button(intent: AMRPlaybackCommandIntent(command: .playPause)) {
                            Image(systemName: context.state.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.title2)
                        }
                        .buttonStyle(.plain)

                        Button(intent: AMRPlaybackCommandIntent(command: .nextTrack)) {
                            Image(systemName: "forward.fill")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .foregroundStyle(Color(red: 1.0, green: 0.24, blue: 0.52))
            } compactTrailing: {
                Text(context.state.qualityLabel)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.cyan)
            } minimal: {
                Image(systemName: "hifispeaker.fill")
                    .foregroundStyle(Color(red: 1.0, green: 0.24, blue: 0.52))
            }
        }
    }
}
