import AMRKit
import AppIntents
import SwiftUI
import UIKit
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
        .description("Toggles bit-perfect playback on your connected AMR audio server.")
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
        .description("Starts your personal radio station on your connected AMR audio server.")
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
        .description("Toggles Late Night Dynamic Range Compression on your connected AMR audio server.")
    }
}

struct AMRVoiceDuckingControlWidget: ControlWidget {
    static let kind = "org.ksholokhov.amr.control.ducking"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: AMRToggleVoiceDuckingIntent()) {
                Label("Duck −80%", systemImage: "speaker.wave.1.fill")
            }
        }
        .displayName("AMR Voice Ducking (−80%)")
        .description("Instantly lowers volume by 80% for quick conversations.")
    }
}

struct AMRStopAfterTrackControlWidget: ControlWidget {
    static let kind = "org.ksholokhov.amr.control.stopafter"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: AMRToggleStopAfterTrackIntent()) {
                Label("Stop After", systemImage: "stop.circle.fill")
            }
        }
        .displayName("AMR Stop After Track")
        .description("Stops playback automatically after the current song ends.")
    }
}

struct AMRAmpPowerControlWidget: ControlWidget {
    static let kind = "org.ksholokhov.amr.control.amppower"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: AMRToggleAmpPowerIntent()) {
                Label("Amp Power", systemImage: "power")
            }
        }
        .displayName("AMR Amplifier Power")
        .description("Toggles external TCP amplifier Power or Standby.")
    }
}

struct AMRDSPPresetControlWidget: ControlWidget {
    static let kind = "org.ksholokhov.amr.control.dspcycle"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: AMRCycleDSPPresetIntent()) {
                Label("DSP Preset", systemImage: "cpu")
            }
        }
        .displayName("AMR Cycle DSP Preset")
        .description("Switches between your configured 64-bit DSP / SDM presets.")
    }
}

// MARK: - Home Screen Quick-Remote Widget (`SystemSmall` & `SystemMedium`)

private struct AMRHomeQuickEntry: TimelineEntry {
    let date: Date
    let snapshot: AMRWidgetSnapshot?
    let artworkData: Data?
}

private struct AMRHomeQuickProvider: TimelineProvider {
    func placeholder(in context: Context) -> AMRHomeQuickEntry {
        AMRHomeQuickEntry(
            date: .now,
            snapshot: AMRWidgetSnapshot(
                trackTitle: "Time",
                artist: "Pink Floyd",
                album: "The Dark Side of the Moon",
                isPlaying: true,
                qualityLabel: "ALAC 24/192",
                isHiRes: true,
                hostName: "Studio Mac"
            ),
            artworkData: nil
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (AMRHomeQuickEntry) -> Void) {
        completion(currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AMRHomeQuickEntry>) -> Void) {
        let entry = currentEntry()
        completion(Timeline(entries: [entry], policy: .never))
    }

    private func currentEntry() -> AMRHomeQuickEntry {
        AMRHomeQuickEntry(
            date: .now,
            snapshot: AMRWidgetSnapshotStore.load(),
            artworkData: AMRWidgetSnapshotStore.loadArtworkData()
        )
    }
}

struct AMRHomeQuickWidget: Widget {
    static let kind = "org.ksholokhov.amr.widget.quickremote"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: AMRHomeQuickProvider()) { entry in
            AMRHomeQuickWidgetView(snapshot: entry.snapshot, artworkData: entry.artworkData)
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
        .description("Live track info, Hi-Res format badge, Play/Pause, Skip, My Station, StandBy TV, and DSP controls.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct AMRHomeQuickWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: AMRWidgetSnapshot?
    let artworkData: Data?

    private var hasTrack: Bool { snapshot?.hasTrack == true }
    private var isPlaying: Bool { snapshot?.isPlaying == true }
    private var badgeColor: Color {
        if snapshot?.isDSD == true || snapshot?.isSDMLink == true {
            return Color(red: 0.75, green: 0.52, blue: 0.99)
        }
        if snapshot?.isHiRes == true {
            return Color(red: 0.19, green: 0.82, blue: 0.35)
        }
        return Color(red: 0.39, green: 0.82, blue: 1.0)
    }

    var body: some View {
        if family == .systemSmall {
            smallLayout
        } else {
            mediumLayout
        }
    }

    @ViewBuilder
    private func coverThumbnail(size: CGFloat, cornerRadius: CGFloat) -> some View {
        if let artworkData, let uiImg = UIImage(data: artworkData) {
            Image(uiImage: uiImg)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
                )
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.white.opacity(0.10))
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: size * 0.52, weight: .bold))
                    .foregroundStyle(Color(red: 0.98, green: 0.18, blue: 0.28))
            }
            .frame(width: size, height: size)
        }
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                coverThumbnail(size: 36, cornerRadius: 9)

                VStack(alignment: .leading, spacing: 1) {
                    if let snapshot, snapshot.hasTrack {
                        Text(snapshot.compactFormatBadge)
                            .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                            .foregroundStyle(badgeColor)
                            .lineLimit(1)
                        Text(snapshot.trackTitle)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(snapshot.artist.isEmpty ? "AMR" : snapshot.artist)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.60))
                            .lineLimit(1)
                    } else {
                        Text(verbatim: "AMR")
                            .font(.system(size: 12, weight: .heavy))
                            .tracking(0.8)
                            .foregroundStyle(.white)
                        Text(AMRLocalization.string("widget.ready", en: "Hi-Fi Remote", ru: "Hi-Fi Пульт"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 2)

            Button(intent: AMRPlayMyStationIntent()) {
                HStack(spacing: 5) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 11, weight: .bold))
                    Text(AMRLocalization.string("plaque.personal_title", en: "My Station", ru: "Моя станция"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)

            HStack(spacing: 7) {
                Button(intent: AMRPlaybackCommandIntent(command: .previousTrack)) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("player.previous", en: "Previous Track", ru: "Предыдущий трек"))

                Button(intent: AMRTogglePlayPauseIntent()) {
                    Image(systemName: hasTrack ? (isPlaying ? "pause.fill" : "play.fill") : "playpause.fill")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("player.play_pause", en: "Play / Pause", ru: "Пуск / Пауза"))

                Button(intent: AMRNextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("player.next", en: "Next Track", ru: "Следующий трек"))
            }
        }
    }

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                coverThumbnail(size: 48, cornerRadius: 11)

                VStack(alignment: .leading, spacing: 2) {
                    if let snapshot, snapshot.hasTrack {
                        HStack(spacing: 5) {
                            Text(snapshot.compactFormatBadge)
                                .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                                .foregroundStyle(badgeColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(badgeColor.opacity(0.16), in: Capsule())

                            if snapshot.isExternalAmpActive {
                                Circle()
                                    .fill(snapshot.ampPoweredOn ? Color(red: 0.19, green: 0.82, blue: 0.35) : Color.orange)
                                    .frame(width: 6, height: 6)
                            }
                            if snapshot.isDucked {
                                Text(verbatim: "−80%")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.orange)
                            }
                        }

                        Text(snapshot.trackTitle)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(snapshot.artist.isEmpty ? (snapshot.hostName.isEmpty ? "AMR Client" : snapshot.hostName) : snapshot.artist)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    } else {
                        Text(verbatim: "AMR Client")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(.white)
                        Text(AMRLocalization.string("widget.subtitle", en: "Bit-Perfect Studio Remote", ru: "Bit-Perfect пульт управления"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.58))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 5) {
                    Link(destination: URL(string: "amr://open/standby")!) {
                        HStack(spacing: 4) {
                            Image(systemName: "tv")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(AMRLocalization.string("widget.tv_short", en: "TV", ru: "ТВ"))
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.10), in: Capsule())
                    }

                    Link(destination: URL(string: "amr://open/signal")!) {
                        HStack(spacing: 4) {
                            Image(systemName: "cpu")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(verbatim: "DSP")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.10), in: Capsule())
                    }
                }
            }

            HStack(spacing: 7) {
                Button(intent: AMRPlayMyStationIntent()) {
                    HStack(spacing: 4) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 11.5, weight: .bold))
                        Text(AMRLocalization.string("plaque.personal_title", en: "My Station", ru: "Моя станция"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(intent: AMRToggleVoiceDuckingIntent()) {
                    Image(systemName: "speaker.wave.1.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(snapshot?.isDucked == true ? Color.orange : .white.opacity(0.85))
                        .frame(width: 34, height: 36)
                        .background((snapshot?.isDucked == true ? Color.orange.opacity(0.20) : Color.white.opacity(0.10)), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("signal.duck_btn", en: "Duck −80%", ru: "Приглушить −80%"))

                Button(intent: AMRToggleLateNightIntent()) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(snapshot?.lateNightEnabled == true ? Color.orange : .white.opacity(0.85))
                        .frame(width: 34, height: 36)
                        .background((snapshot?.lateNightEnabled == true ? Color.orange.opacity(0.20) : Color.white.opacity(0.10)), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("widget.late_night", en: "Late Night Mode", ru: "Ночной режим"))

                Spacer(minLength: 2)

                Button(intent: AMRPlaybackCommandIntent(command: .previousTrack)) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("player.previous", en: "Previous Track", ru: "Предыдущий трек"))

                Button(intent: AMRTogglePlayPauseIntent()) {
                    Image(systemName: hasTrack ? (isPlaying ? "pause.fill" : "play.fill") : "playpause.fill")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 46, height: 36)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("player.play_pause", en: "Play / Pause", ru: "Пуск / Пауза"))

                Button(intent: AMRNextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(AMRLocalization.string("player.next", en: "Next Track", ru: "Следующий трек"))
            }
        }
    }
}
