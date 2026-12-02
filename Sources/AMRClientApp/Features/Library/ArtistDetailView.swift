import AMRKit
import SwiftUI

/// Detailed Library Artist view matching PWA (`get_library_artist_detail`):
/// shows the artist's albums and songs in the user's Library, Play/Shuffle controls,
/// plus an explicit Artist Radio button instead of launching radio directly from the Library list.
public struct ArtistDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: AMRSessionStore
    public let artist: ArtistInfo
    public var onLaunchSonicBridge: ((String) -> Void)?

    @State private var detail: ArtistLibraryDetailResponse?
    @State private var isLoading = true
    @State private var selectedAlbum: AlbumInfo?
    @State private var actionTrack: TrackInfo?
    @State private var showRemoveArtistConfirm = false

    public init(
        session: AMRSessionStore,
        artist: ArtistInfo,
        onLaunchSonicBridge: ((String) -> Void)? = nil
    ) {
        self.session = session
        self.artist = artist
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    private var displayName: String {
        let resolved = detail?.artist.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return resolved.isEmpty ? artist.name : resolved
    }

    private var albums: [AlbumInfo] {
        if let loaded = detail?.albums, !loaded.isEmpty {
            return loaded
        }
        return session.albums.filter {
            $0.artist.localizedCaseInsensitiveCompare(artist.name) == .orderedSame
        }
    }

    private var songs: [TrackInfo] {
        if let loaded = detail?.songs, !loaded.isEmpty {
            return loaded
        }
        return session.songs.filter {
            $0.artist.localizedCaseInsensitiveCompare(artist.name) == .orderedSame
        }
    }

    private var artworkPath: String? {
        if let art = detail?.artwork, !art.isEmpty { return art }
        if let art = artist.artwork, !art.isEmpty { return art }
        if let albArt = albums.first(where: { !$0.artwork.isEmpty })?.artwork { return albArt }
        return songs.first(where: { !$0.artworkUrl.isEmpty })?.artworkUrl
    }

    private var statsText: String {
        let albumTotal = max(detail?.albumCount ?? 0, albums.count, artist.albumCount ?? 0)
        let songTotal = max(detail?.trackCount ?? 0, songs.count, artist.trackCount ?? 0)
        return AMRLocalization.format(
            "artist.detail.stats",
            en: "%d albums • %d songs",
            ru: "Альбомов: %d • Треков: %d",
            albumTotal,
            songTotal
        )
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                headerCard

                if isLoading && albums.isEmpty && songs.isEmpty {
                    ProgressView()
                        .tint(OLEDTheme.crimsonLive)
                        .frame(maxWidth: .infinity, minHeight: 140)
                } else {
                    if !albums.isEmpty {
                        albumsSection
                    }

                    if !songs.isEmpty {
                        songsSection
                    }

                    if albums.isEmpty && songs.isEmpty {
                        Text(
                            AMRLocalization.string(
                                "artist.detail.empty",
                                en: "No library albums or tracks found for this artist.",
                                ru: "Для этого артиста в медиатеке не найдено альбомов и треков."
                            )
                        )
                        .font(.subheadline)
                        .foregroundStyle(OLEDTheme.secondaryText)
                    }
                }
            }
            .padding(16)
        }
        .amrTabBarScrollClearance(extra: 16)
        .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
        .navigationTitle(displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: artist.stableId) {
            isLoading = true
            if let loaded = try? await session.fetchLibraryArtistDetail(artist: artist.name) {
                detail = loaded
            }
            isLoading = false
        }
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(
                session: session,
                album: album,
                isLibrarySource: true,
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { selectedAlbum = $0 },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .confirmationDialog(
            AMRLocalization.format("artist.confirm_delete", en: "Remove all tracks by “%@” from your Music Library?", ru: "Удалить все треки «%@» из медиатеки Music?", displayName),
            isPresented: $showRemoveArtistConfirm,
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("artist.remove_btn", en: "Remove Artist", ru: "Удалить артиста"), role: .destructive) {
                Task {
                    await session.removeArtistFromLibrary(artist: displayName, id: artist.id)
                    dismiss()
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                Group {
                    if let artworkPath, !artworkPath.isEmpty {
                        ArtworkImageView(
                            artworkPath: artworkPath,
                            transport: session.currentTransport,
                            cornerRadius: 42,
                            fallbackSymbol: "music.mic"
                        )
                    } else {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                            Text(String(displayName.prefix(1)).uppercased())
                                .font(.title.bold())
                                .foregroundStyle(OLEDTheme.primaryText)
                        }
                    }
                }
                .frame(width: 84, height: 84)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.28), radius: 12, y: 5)

                VStack(alignment: .leading, spacing: 5) {
                    Text(displayName)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(OLEDTheme.primaryText)
                        .lineLimit(2)

                    Text(statsText)
                        .font(.caption.monospaced())
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .singleLineNoWrap()
                }
            }

            HStack(spacing: 10) {
                if !songs.isEmpty {
                    Button {
                        HapticsManager.transportAction()
                        Task {
                            await session.playTrackWindow(
                                tracks: songs,
                                at: 0,
                                shuffle: false,
                                queueName: displayName
                            )
                        }
                    } label: {
                        Label(AMRLocalization.string("common.play", en: "Play", ru: "Слушать"), systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(OLEDTheme.crimsonLive)

                    Button {
                        HapticsManager.transportAction()
                        Task {
                            await session.playTrackWindow(
                                tracks: songs,
                                at: 0,
                                shuffle: true,
                                queueName: displayName
                            )
                        }
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.subheadline.weight(.bold))
                    }
                    .buttonStyle(.bordered)
                    .tint(OLEDTheme.primaryText)
                }

                Button {
                    HapticsManager.transportAction()
                    Task { await session.createRadioFromArtist(displayName) }
                } label: {
                    Label(AMRLocalization.string("artist.radio_btn", en: "Radio", ru: "Радио"), systemImage: "dot.radiowaves.left.and.right")
                        .font(.subheadline.weight(.semibold))
                        .singleLineNoWrap(fixedHorizontal: true)
                }
                .buttonStyle(.bordered)
                .tint(OLEDTheme.cyanICE)

                if (session.deviceAuth?.allowLibraryModification ?? true) && (!albums.isEmpty || !songs.isEmpty) {
                    Button(role: .destructive) {
                        HapticsManager.tap()
                        showRemoveArtistConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(OLEDTheme.crimsonLive)
                    .accessibilityLabel(AMRLocalization.string("artist.remove_btn", en: "Remove Artist", ru: "Удалить артиста"))
                }

                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private var albumsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AMRLocalization.string("artist.albums_in_lib", en: "Albums in Library", ru: "Альбомы в медиатеке"))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(OLEDTheme.primaryText)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 140, maximum: 185), spacing: 14)],
                spacing: 16
            ) {
                ForEach(albums) { album in
                    Button {
                        HapticsManager.tap()
                        selectedAlbum = album
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ArtworkImageView(
                                artworkPath: album.artwork,
                                transport: session.currentTransport,
                                cornerRadius: 12,
                                fallbackSymbol: "square.stack"
                            )
                            .aspectRatio(1, contentMode: .fit)

                            Text(album.name)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(OLEDTheme.primaryText)
                                .lineLimit(1)

                            if let year = album.formattedReleaseYear, !year.isEmpty {
                                Text(year)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(OLEDTheme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var songsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AMRLocalization.string("artist.songs_in_lib", en: "Songs in Library", ru: "Треки в медиатеке"))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(OLEDTheme.primaryText)

            VStack(spacing: 0) {
                ForEach(Array(songs.enumerated()), id: \.offset) { idx, track in
                    TrackRowView(
                        session: session,
                        track: track,
                        onPlay: {
                            Task {
                                await session.playTrackWindow(
                                    tracks: songs,
                                    at: idx,
                                    shuffle: false,
                                    queueName: displayName
                                )
                            }
                        }
                    ) {
                        actionTrack = track
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)

                    if idx < songs.count - 1 {
                        Divider().background(OLEDTheme.hairlineBorder)
                    }
                }
            }
            .background(OLEDTheme.surfaceBase, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
            )
        }
    }
}
