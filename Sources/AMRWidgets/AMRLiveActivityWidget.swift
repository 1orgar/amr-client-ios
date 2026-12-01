import ActivityKit
import AMRKit
import SwiftUI
import WidgetKit

@main
struct AMRWidgetsBundle: WidgetBundle {
    var body: some Widget {
        AMRPlaybackLiveActivity()
    }
}

struct AMRPlaybackLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AMRPlaybackActivityAttributes.self) { context in
            HStack(spacing: 12) {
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

                Spacer()

                Text(context.state.qualityLabel)
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(.cyan)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.10), in: Capsule())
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
