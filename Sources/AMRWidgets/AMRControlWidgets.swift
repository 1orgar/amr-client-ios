import AMRKit
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - iOS Control Center & Action Button Controls (`ControlWidget`)

struct AMRPlayPauseControlWidget: ControlWidget {
    static let kind = "org.ksholokhov.amr.control.playpause"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: AMRTogglePlayPauseIntent()) {
                Label("Play / Pause", systemImage: "playpause.fill")
            }
        }
        .displayName("AMR Play / Pause")
        .description("Toggles bit-perfect playback on your connected Mac.")
    }
}

struct AMRMyStationControlWidget: ControlWidget {
    static let kind = "org.ksholokhov.amr.control.mystation"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: AMRPlayMyStationIntent()) {
                Label("My Station", systemImage: "dot.radiowaves.left.and.right")
            }
        }
        .displayName("AMR My Station")
        .description("Starts your personal Apple Music station on Mac.")
    }
}

struct AMRLateNightControlWidget: ControlWidget {
    static let kind = "org.ksholokhov.amr.control.latenight"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: AMRToggleLateNightIntent()) {
                Label("Late Night", systemImage: "moon.stars.fill")
            }
        }
        .displayName("AMR Late Night DRC")
        .description("Toggles Late Night Dynamic Range Compression on Mac.")
    }
}

// MARK: - Home Screen Quick-Remote Widget (`SystemSmall` & `SystemMedium`)

private struct AMRHomeQuickEntry: TimelineEntry {
    let date: Date
}

private struct AMRHomeQuickProvider: TimelineProvider {
    func placeholder(in context: Context) -> AMRHomeQuickEntry {
        AMRHomeQuickEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (AMRHomeQuickEntry) -> Void) {
        completion(AMRHomeQuickEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AMRHomeQuickEntry>) -> Void) {
        let entry = AMRHomeQuickEntry(date: .now)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct AMRHomeQuickWidget: Widget {
    static let kind = "org.ksholokhov.amr.widget.quickremote"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: AMRHomeQuickProvider()) { _ in
            AMRHomeQuickWidgetView()
                .containerBackground(for: .widget) {
                    ZStack {
                        Color(red: 0.05, green: 0.05, blue: 0.07)
                        RadialGradient(
                            colors: [Color(red: 0.98, green: 0.18, blue: 0.28).opacity(0.24), .clear],
                            center: .topLeading,
                            startRadius: 8,
                            endRadius: 190
                        )
                        RadialGradient(
                            colors: [Color(red: 0.28, green: 0.62, blue: 1.0).opacity(0.18), .clear],
                            center: .bottomTrailing,
                            startRadius: 8,
                            endRadius: 180
                        )
                    }
                }
        }
        .configurationDisplayName("AMR Quick Remote")
        .description("Instant Play/Pause, Skip, My Station, StandBy TV, and Signal Path controls.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct AMRHomeQuickWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .systemSmall {
            smallLayout
        } else {
            mediumLayout
        }
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(red: 0.98, green: 0.18, blue: 0.28))
                Text("AMR")
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(.white)
                Spacer()
                Link(destination: URL(string: "amr://open/signal")!) {
                    Image(systemName: "cpu")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
            }

            Spacer(minLength: 2)

            Button(intent: AMRPlayMyStationIntent()) {
                HStack(spacing: 5) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("My Station")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                Button(intent: AMRPlaybackCommandIntent(command: .previousTrack)) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(intent: AMRTogglePlayPauseIntent()) {
                    Image(systemName: "playpause.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(intent: AMRNextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color(red: 0.98, green: 0.18, blue: 0.28))

                VStack(alignment: .leading, spacing: 1) {
                    Text("AMR Client")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                    Text("Bit-Perfect Studio Remote")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                }

                Spacer()

                Link(destination: URL(string: "amr://open/standby")!) {
                    HStack(spacing: 4) {
                        Image(systemName: "tv")
                            .font(.system(size: 11, weight: .semibold))
                        Text("TV")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.10), in: Capsule())
                }

                Link(destination: URL(string: "amr://open/signal")!) {
                    HStack(spacing: 4) {
                        Image(systemName: "cpu")
                            .font(.system(size: 11, weight: .semibold))
                        Text("DSP")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.10), in: Capsule())
                }
            }

            HStack(spacing: 8) {
                Button(intent: AMRPlayMyStationIntent()) {
                    HStack(spacing: 5) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 12, weight: .bold))
                        Text("My Station")
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(intent: AMRToggleLateNightIntent()) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Button(intent: AMRPlaybackCommandIntent(command: .previousTrack)) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 36)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(intent: AMRTogglePlayPauseIntent()) {
                    Image(systemName: "playpause.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 50, height: 36)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)

                Button(intent: AMRNextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 36)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
