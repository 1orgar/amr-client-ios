import AMRKit
import SwiftUI
import WidgetKit

@main
struct AMRWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        AMRWatchNowPlayingWidget()
    }
}

private struct AMRWatchWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: AMRWidgetSnapshot?
}

private struct AMRWatchWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> AMRWatchWidgetEntry {
        AMRWatchWidgetEntry(
            date: .now,
            snapshot: AMRWidgetSnapshot(
                trackTitle: "Time",
                artist: "Pink Floyd",
                isPlaying: true,
                qualityLabel: "DSD256",
                isHiRes: true,
                isDSD: true,
                hostName: "Studio Mac"
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (AMRWatchWidgetEntry) -> Void) {
        completion(AMRWatchWidgetEntry(date: .now, snapshot: AMRWidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AMRWatchWidgetEntry>) -> Void) {
        let entry = AMRWatchWidgetEntry(date: .now, snapshot: AMRWidgetSnapshotStore.load())
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct AMRWatchNowPlayingWidget: Widget {
    static let kind = "org.ksholokhov.amr.watch.complication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: AMRWatchWidgetProvider()) { entry in
            AMRWatchComplicationView(snapshot: entry.snapshot)
                .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("AMR Hi-Fi")
        .description("Live audio format badge (DSD / Hi-Res) and Now Playing status from your AMR Mac server.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryRectangular,
            .accessoryInline,
            .accessoryCorner
        ])
    }
}

private struct AMRWatchComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: AMRWidgetSnapshot?

    private var formatBadge: String {
        snapshot?.compactFormatBadge ?? "AMR"
    }

    private var accentColor: Color {
        if snapshot?.isDSD == true || snapshot?.isSDMLink == true {
            return Color(red: 0.75, green: 0.52, blue: 0.99)
        }
        if snapshot?.isHiRes == true {
            return Color(red: 0.19, green: 0.82, blue: 0.35)
        }
        return Color(red: 0.98, green: 0.18, blue: 0.28)
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            circularView
        case .accessoryRectangular:
            rectangularView
        case .accessoryInline:
            inlineView
        case .accessoryCorner:
            cornerView
        default:
            circularView
        }
    }

    private var circularView: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1.5) {
                Image(systemName: snapshot?.isPlaying == true ? "waveform" : "hifispeaker.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(accentColor)
                Text(formatBadge)
                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
            }
            .padding(3)
        }
    }

    private var rectangularView: some View {
        VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 4) {
                Image(systemName: snapshot?.isPlaying == true ? "waveform" : "hifispeaker.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(accentColor)
                Text(formatBadge)
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundStyle(accentColor)
                Spacer(minLength: 2)
                if snapshot?.isExternalAmpActive == true {
                    Text(snapshot?.ampPoweredOn == true ? "AMP" : "STBY")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(snapshot?.ampPoweredOn == true ? .green : .orange)
                }
            }

            if let snapshot, snapshot.hasTrack {
                Text(snapshot.trackTitle)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                Text(snapshot.artist.isEmpty ? "AMR" : snapshot.artist)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(verbatim: "AMR Client")
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                Text(AMRLocalization.string("widget.ready", en: "Hi-Fi Remote", ru: "Hi-Fi Пульт"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var inlineView: some View {
        if let snapshot, snapshot.hasTrack {
            Label("\(formatBadge) • \(snapshot.trackTitle)", systemImage: snapshot.isPlaying ? "waveform" : "hifispeaker.fill")
        } else {
            Label("AMR • \(formatBadge)", systemImage: "hifispeaker.fill")
        }
    }

    private var cornerView: some View {
        Image(systemName: snapshot?.isPlaying == true ? "waveform" : "hifispeaker.fill")
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(accentColor)
            .widgetLabel {
                Text(formatBadge)
            }
    }
}
