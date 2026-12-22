import AMRKit
import SwiftUI
import WatchKit

/// Quick-launch Stations & Playlists browser for Apple Watch.
struct WatchLibraryView: View {
    @Bindable var session: AMRSessionStore
    @Binding var selectedTab: Int

    var body: some View {
        NavigationStack {
            List {
                // Stations (My Station, Discovery, custom radio stations)
                if !session.stations.isEmpty {
                    Section(AMRLocalization.string("watch.library.stations", en: "Stations", ru: "Станции")) {
                        ForEach(session.stations) { station in
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                selectedTab = 0
                                Task { await session.playStation(station) }
                            } label: {
                                HStack(spacing: 8) {
                                    WatchArtworkView(
                                        artworkPath: station.artwork,
                                        transport: session.currentTransport,
                                        cornerRadius: 6,
                                        fallbackSymbol: "dot.radiowaves.left.and.right",
                                        maxPixelSize: 96
                                    )
                                    .frame(width: 32, height: 32)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(station.name)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        if !station.subtitle.isEmpty {
                                            Text(station.subtitle)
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

                // Playlists
                Section(AMRLocalization.string("watch.library.playlists", en: "Playlists", ru: "Плейлисты")) {
                    if session.playlists.isEmpty {
                        Text(AMRLocalization.string("watch.library.empty", en: "No playlists synced", ru: "Плейлисты не загружены"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(session.playlists.prefix(40))) { playlist in
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                selectedTab = 0
                                Task { await session.playPlaylist(playlist) }
                            } label: {
                                HStack(spacing: 8) {
                                    WatchArtworkView(
                                        artworkPath: playlist.artworkUrl,
                                        transport: session.currentTransport,
                                        cornerRadius: 6,
                                        fallbackSymbol: "music.note.list",
                                        maxPixelSize: 96
                                    )
                                    .frame(width: 30, height: 30)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(playlist.name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        if playlist.trackCount > 0 {
                                            Text(AMRLocalization.tracksCount(playlist.trackCount))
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
            }
            .navigationTitle(AMRLocalization.string("watch.tab.library", en: "Library", ru: "Медиатека"))
        }
    }
}
