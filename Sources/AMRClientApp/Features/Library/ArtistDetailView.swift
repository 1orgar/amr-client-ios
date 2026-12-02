import AMRKit
import SwiftUI

/// Detailed Library Artist view matching PWA (`15-artist-detail-albums-and-songs.js`):
/// shows the artist's albums and songs in the user's Library, PWA capsule controls
/// (solid white `▶ Play`, `🔀 Shuffle`, `Artist Radio`, crimson `🗑 Remove from Library`),
/// and inline album/song management.
public struct ArtistDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var session: AMRSessionStore
    public let artist: ArtistInfo
    public var onLaunchSonicBridge: ((String) -> Void)?

    @State private var detail: ArtistLibraryDetailResponse?
    @State private var isLoading = true
    @State private var selectedAlbum: AlbumInfo?
    @State private var actionTrack: TrackInfo?
    @State private var showRemoveArtistConfirm = false

    private var isWide: Bool { horizontalSizeClass == .regular }
    private var canModifyLibrary: Bool { session.deviceAuth?.allowLibraryModification ?? true }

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
            en: "%d albums • %d tracks in Library",
            ru: "Альбомов: %d • Треков в медиатеке: %d",
            albumTotal,
            songTotal
        )
    }

    public var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                pwaArtistHeader

                Divider().background(OLEDTheme.hairlineBorder)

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
                                en: "No saved albums or tracks found for this artist.",
                                ru: "Нет сохранённых треков этого исполнителя."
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
            AMRLocalization.format(
                "artist.confirm_delete",
                en: "Remove all tracks by “%@” from your Music Library?",
                ru: "Удалить все треки «%@» из медиатеки Music?",
                displayName
            ),
            isPresented: $showRemoveArtistConfirm,
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("artist.remove_btn", en: "Remove from Library", ru: "Удалить из медиатеки"), role: .destructive) {
                Task {
                    await session.removeArtistFromLibrary(artist: displayName, id: artist.id)
                    dismiss()
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
        }
    }

    // MARK: - PWA Header (`#library-artist-detail-pane`)

    private var pwaArtistHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(AMRLocalization.string("artist.eyebrow", en: "ARTIST", ru: "ИСПОЛНИТЕЛЬ"))
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(OLEDTheme.secondaryText)

                Text(displayName)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(2)

                Text(statsText)
                    .font(.system(size: 13.5))
                    .foregroundStyle(OLEDTheme.secondaryText)
            }

            HStack(alignment: .top, spacing: 14) {
                Group {
                    if let artworkPath, !artworkPath.isEmpty {
                        ArtworkImageView(
                            artworkPath: artworkPath,
                            transport: session.currentTransport,
                            cornerRadius: 48,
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
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.32), radius: 12, y: 5)

                WrappingPillsLayout(spacing: 8) {
                    if !songs.isEmpty {
                        // Solid White Play Pill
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
                            HStack(spacing: 6) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 12, weight: .bold))
                                Text(AMRLocalization.string("common.play", en: "Play", ru: "Слушать"))
                                    .font(.system(size: 13.5, weight: .bold))
                            }
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Color.white, in: Capsule())
                            .singleLineNoWrap(fixedHorizontal: true)
                        }
                        .buttonStyle(.plain)

                        // Shuffle Pill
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
                            HStack(spacing: 6) {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(AMRLocalization.string("common.shuffle", en: "Shuffle", ru: "Перемешать"))
                                    .font(.system(size: 13.5, weight: .semibold))
                            }
                            .foregroundStyle(OLEDTheme.primaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(OLEDTheme.surfaceCard, in: Capsule())
                            .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                            .singleLineNoWrap(fixedHorizontal: true)
                        }
                        .buttonStyle(.plain)
                    }

                    // Artist Radio Pill
                    Button {
                        HapticsManager.transportAction()
                        Task { await session.createRadioFromArtist(displayName) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(OLEDTheme.cyanICE)
                            Text(AMRLocalization.string("artist.radio", en: "Artist Radio", ru: "Радио по артисту"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(OLEDTheme.primaryText)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(OLEDTheme.surfaceCard, in: Capsule())
                        .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                        .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .buttonStyle(.plain)

                    // Crimson Remove Artist Pill
                    if canModifyLibrary && (!albums.isEmpty || !songs.isEmpty) {
                        Button {
                            HapticsManager.tap()
                            showRemoveArtistConfirm = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "trash")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(AMRLocalization.string("album.remove_lib", en: "Remove from Library", ru: "Удалить из медиатеки"))
                                    .font(.system(size: 13.5, weight: .semibold))
                            }
                            .foregroundStyle(OLEDTheme.crimsonLive)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(OLEDTheme.crimsonLive.opacity(0.12), in: Capsule())
                            .overlay(Capsule().stroke(OLEDTheme.crimsonLive.opacity(0.32), lineWidth: 1))
                            .singleLineNoWrap(fixedHorizontal: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var albumsSection: some View {
        let cols: [GridItem] = isWide
            ? [GridItem(.adaptive(minimum: 155, maximum: 200), spacing: 16)]
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

        return VStack(alignment: .leading, spacing: 12) {
            Text(AMRLocalization.string("artist.albums_in_lib_caps", en: "ALBUMS IN LIBRARY", ru: "АЛЬБОМЫ В МЕДИАТЕКЕ"))
                .font(.system(size: 11.5, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(OLEDTheme.secondaryText)

            LazyVGrid(columns: cols, spacing: 16) {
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
                    .contextMenu {
                        Button {
                            Task { await session.playAlbum(album) }
                        } label: {
                            Label(AMRLocalization.string("album.play", en: "Play Album", ru: "Слушать альбом"), systemImage: "play.fill")
                        }
                        if canModifyLibrary {
                            Button(role: .destructive) {
                                Task {
                                    await session.removeAlbumFromLibrary(album)
                                    detail = try? await session.fetchLibraryArtistDetail(artist: artist.name)
                                }
                            } label: {
                                Label(AMRLocalization.string("album.remove_lib", en: "Remove from Library", ru: "Удалить из медиатеки"), systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    private var songsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(AMRLocalization.string("artist.songs_in_lib_caps", en: "TRACKS IN LIBRARY", ru: "ТРЕКИ В МЕДИАТЕКЕ"))
                .font(.system(size: 11.5, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(OLEDTheme.secondaryText)

            VStack(spacing: 0) {
                ForEach(Array(songs.enumerated()), id: \.offset) { idx, track in
                    TrackRowView(
                        session: session,
                        track: track,
                        showInlineLibraryAction: true,
                        forceLibrarySavedState: true,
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
