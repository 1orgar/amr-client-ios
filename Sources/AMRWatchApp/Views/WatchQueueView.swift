import AMRKit
import SwiftUI
import WatchKit

/// Playback Queue screen for Apple Watch with Shuffle/Repeat toggles and 1-tap jump to any queued track.
struct WatchQueueView: View {
    @Bindable var session: AMRSessionStore

    private var status: PlayerStatus { session.playerStatus }
    private var queue: PlaybackQueueInfo { session.queue }

    private var repeatSymbol: String {
        switch status.repeatMode.lowercased() {
        case "one": return "repeat.1"
        default: return "repeat"
        }
    }

    private var isRepeatActive: Bool {
        let mode = status.repeatMode.lowercased()
        return mode == "all" || mode == "one"
    }

    private var upcomingOffsetInStore: Int {
        let base: [TrackInfo]
        if !queue.upcomingTracks.isEmpty {
            base = queue.upcomingTracks
        } else {
            let idx = queue.currentIndex
            guard idx + 1 < queue.tracks.count else { return 0 }
            base = Array(queue.tracks[(idx + 1)...])
        }
        if let cur = status.track,
           let first = base.first,
           first.name == cur.name && first.artist == cur.artist {
            return 1
        }
        return 0
    }

    private var resolvedUpcomingTracks: [TrackInfo] {
        var upcoming: [TrackInfo]
        if !queue.upcomingTracks.isEmpty {
            upcoming = queue.upcomingTracks
        } else {
            let idx = queue.currentIndex
            if idx + 1 < queue.tracks.count {
                upcoming = Array(queue.tracks[(idx + 1)...])
            } else {
                return []
            }
        }
        if upcomingOffsetInStore == 1 && !upcoming.isEmpty {
            upcoming.removeFirst()
        }
        return upcoming
    }

    var body: some View {
        NavigationStack {
            List {
                // Quick Shuffle & Repeat controls
                Section {
                    HStack(spacing: 8) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.toggleShuffle() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "shuffle")
                                Text(AMRLocalization.string("watch.queue.shuffle", en: "Shuffle", ru: "Микс"))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(status.shuffle ? Color.accentColor.opacity(0.32) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(status.shuffle ? Color.accentColor : .white)
                        }
                        .buttonStyle(.plain)
                        .disabled(status.isRadio)
                        .opacity(status.isRadio ? 0.45 : 1.0)

                        Button {
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.cycleRepeat() }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: repeatSymbol)
                                Text(AMRLocalization.string("watch.queue.repeat", en: "Repeat", ru: "Повтор"))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(isRepeatActive ? Color.accentColor.opacity(0.32) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(isRepeatActive ? Color.accentColor : .white)
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                }

                // Current track
                if let current = status.track {
                    Section(AMRLocalization.string("watch.queue.now_playing", en: "Now Playing", ru: "Сейчас играет")) {
                        HStack(spacing: 8) {
                            WatchArtworkView(
                                artworkPath: current.resolvedArtworkPath,
                                transport: session.currentTransport,
                                cornerRadius: 6,
                                maxPixelSize: 96,
                                trackSignature: current.canonicalTrackSignature
                            )
                            .frame(width: 32, height: 32)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(current.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .lineLimit(1)
                                Text(current.artist)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                // Up Next
                let upcoming = resolvedUpcomingTracks
                let storeOffset = upcomingOffsetInStore
                Section(AMRLocalization.string("watch.queue.up_next", en: "Up Next", ru: "Далее")) {
                    if upcoming.isEmpty {
                        Text(AMRLocalization.string("watch.queue.empty", en: "Queue is empty", ru: "Очередь пуста"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(upcoming.prefix(40).enumerated()), id: \.offset) { offset, track in
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                Task { await session.playQueueIndex(offset + storeOffset) }
                            } label: {
                                HStack(spacing: 8) {
                                    WatchArtworkView(
                                        artworkPath: track.resolvedArtworkPath,
                                        transport: session.currentTransport,
                                        cornerRadius: 5,
                                        maxPixelSize: 80,
                                        trackSignature: track.canonicalTrackSignature
                                    )
                                    .frame(width: 28, height: 28)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(track.name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(track.artist)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(AMRLocalization.string("watch.tab.queue", en: "Queue", ru: "Очередь"))
        }
    }
}
