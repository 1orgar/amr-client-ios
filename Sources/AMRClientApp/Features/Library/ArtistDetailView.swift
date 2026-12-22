import AMRKit
import SwiftUI

/// Unified Library & Apple Music Catalog Artist Detail view matching PWA (`15-artist-detail-albums-and-songs.js`):
/// supports both `"library"` and `"catalog"` sources via `get_artist_detail`, completeness banner to expand
/// full Apple Music discography, Top Songs + Albums & Releases, Artist Radio, and Library management.
public struct ArtistDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var session: AMRSessionStore
    public let artist: ArtistInfo
    public let initialSource: String
    public let fallbackToSearchOnEmpty: Bool
    public var onFallbackToSearch: ((String) -> Void)?
    public var onLaunchSonicBridge: ((String) -> Void)?

    @State private var activeSource: String
    @State private var detail: ArtistDetailResponse?
    @State private var isLoading = true
    @State private var loadErrorText: String?
    @State private var selectedAlbum: AlbumInfo?
    @State private var actionTrack: TrackInfo?
    @State private var showRemoveArtistConfirm = false
    @State private var albumPendingDelete: AlbumInfo?

    private var isWide: Bool { horizontalSizeClass == .regular }
    private var canModifyLibrary: Bool { session.deviceAuth?.allowLibraryModification ?? true }
    private var isCatalogView: Bool {
        if let det = detail { return !det.isLibraryView }
        return activeSource == "catalog"
    }

    public init(
        session: AMRSessionStore,
        artist: ArtistInfo,
        initialSource: String = "library",
        fallbackToSearchOnEmpty: Bool = false,
        onFallbackToSearch: ((String) -> Void)? = nil,
        onLaunchSonicBridge: ((String) -> Void)? = nil
    ) {
        self.session = session
        self.artist = artist
        let normalized = initialSource.lowercased() == "catalog" ? "catalog" : "library"
        self.initialSource = normalized
        self.fallbackToSearchOnEmpty = fallbackToSearchOnEmpty
        self.onFallbackToSearch = onFallbackToSearch
        self.onLaunchSonicBridge = onLaunchSonicBridge
        self._activeSource = State(initialValue: normalized)
    }

    private var displayName: String {
        let resolved = detail?.artist.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return resolved.isEmpty ? artist.name : resolved
    }

    private var albums: [AlbumInfo] {
        if let loaded = detail?.albums {
            if !loaded.isEmpty || isCatalogView {
                return loaded
            }
        }
        guard !isCatalogView else { return [] }
        return session.albums.filter {
            $0.artist.localizedCaseInsensitiveCompare(artist.name) == .orderedSame
        }
    }

    private var songs: [TrackInfo] {
        if let loaded = detail?.songs {
            if !loaded.isEmpty || isCatalogView {
                return loaded
            }
        }
        guard !isCatalogView else { return [] }
        return session.songs.filter {
            $0.artist.localizedCaseInsensitiveCompare(artist.name) == .orderedSame
        }
    }

    private var artworkPath: String? {
        if let art = detail?.artwork, !art.isEmpty { return art }
        if let art = artist.artwork, !art.isEmpty { return art }
        if let albArt = albums.first(where: { !$0.artwork.isEmpty })?.artwork { return albArt }
        return songs.first(where: { !$0.resolvedArtworkPath.isEmpty })?.resolvedArtworkPath
    }

    private var showFullDiscographyBanner: Bool {
        guard !isCatalogView, let det = detail else { return false }
        return det.catalogAlbumCount > albums.count || det.catalogTrackCount > songs.count
    }

    private var isArtistInLibrary: Bool {
        if let det = detail {
            return det.inLibrary || det.libraryTrackCount > 0 || det.libraryAlbumCount > 0
        }
        return !isCatalogView && (!albums.isEmpty || !songs.isEmpty)
    }

    private var statsText: String {
        if isCatalogView {
            var parts: [String] = []
            if let genre = detail?.genre?.trimmingCharacters(in: .whitespacesAndNewlines), !genre.isEmpty {
                parts.append(genre)
            }
            let albCount = max(detail?.albumCount ?? 0, albums.count)
            let trkCount = max(detail?.trackCount ?? 0, songs.count)
            if albCount > 0 {
                parts.append(AMRLocalization.releasesCount(albCount))
            }
            if trkCount > 0 {
                parts.append(AMRLocalization.topSongsCount(trkCount))
            }
            if let libCount = detail?.libraryTrackCount, libCount > 0 {
                let libLabel = AMRLocalization.string("common.in_lib_prefix", en: "✓ In Library", ru: "✓ В медиатеке")
                parts.append("\(libLabel) (\(AMRLocalization.tracksCount(libCount)))")
            }
            return parts.joined(separator: " • ")
        }
        let albumTotal = max(detail?.albumCount ?? 0, albums.count, artist.albumCount ?? 0)
        let songTotal = max(detail?.trackCount ?? 0, songs.count, artist.trackCount ?? 0)
        let inLibSuffix = AMRLocalization.string("artist.in_library_suffix", en: "in Library", ru: "в медиатеке")
        return "\(AMRLocalization.albumsCount(albumTotal)) • \(AMRLocalization.tracksCount(songTotal)) \(inLibSuffix)"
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
                    if showFullDiscographyBanner {
                        fullDiscographyBanner
                    }

                    if isCatalogView {
                        if !songs.isEmpty {
                            songsSection
                        }
                        if !albums.isEmpty {
                            albumsSection
                        }
                    } else {
                        if !albums.isEmpty {
                            albumsSection
                        }
                        if !songs.isEmpty {
                            songsSection
                        }
                    }

                    if albums.isEmpty && songs.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(
                                loadErrorText
                                    ?? (isCatalogView
                                        ? AMRLocalization.string("artist.detail.catalog_empty", en: "No Apple Music releases found for this artist.", ru: "В Apple Music не найдено релизов этого артиста.")
                                        : AMRLocalization.string("artist.detail.empty", en: "No saved albums or tracks found for this artist.", ru: "Нет сохранённых треков этого артиста."))
                            )
                            .font(.subheadline)
                            .foregroundStyle(loadErrorText != nil ? OLEDTheme.amberWarn : OLEDTheme.secondaryText)

                            if loadErrorText != nil {
                                Button {
                                    HapticsManager.tap()
                                    Task { await loadArtistDetail() }
                                } label: {
                                    Label(
                                        AMRLocalization.string("common.retry", en: "Retry", ru: "Повторить"),
                                        systemImage: "arrow.clockwise"
                                    )
                                    .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .tint(OLEDTheme.primaryText)
                            }
                        }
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
        .task(id: "\(artist.stableId):\(activeSource)") {
            await loadArtistDetail()
        }
        .onChange(of: session.songs.count) { _, _ in
            guard activeSource == "library" else { return }
            Task { await loadArtistDetail(silent: true) }
        }
        .navigationDestination(item: $selectedAlbum) { album in
            AlbumDetailView(
                session: session,
                album: album,
                isLibrarySource: !isCatalogView,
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
            .environment(\.openInlineBooklet, nil)
        }
        .confirmationDialog(
            AMRLocalization.format(
                "artist.confirm_delete",
                en: "Remove all tracks by “%@” from your Apple Music Library?",
                ru: "Удалить все треки «%@» из медиатеки Apple Music?",
                displayName
            ),
            isPresented: $showRemoveArtistConfirm,
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("artist.remove_from_lib", en: "Remove from Library", ru: "Удалить из медиатеки"), role: .destructive) {
                Task {
                    await session.removeArtistFromLibrary(artist: displayName, id: detail?.id ?? artist.id)
                    dismiss()
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
        }
        .confirmationDialog(
            AMRLocalization.format(
                "album.confirm_delete",
                en: "Remove “%@” from your Apple Music Library?",
                ru: "Удалить «%@» из медиатеки Apple Music?",
                albumPendingDelete?.name ?? ""
            ),
            isPresented: Binding(
                get: { albumPendingDelete != nil },
                set: { if !$0 { albumPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let albumToDelete = albumPendingDelete {
                Button(AMRLocalization.string("album.remove_from_lib", en: "Remove from Library", ru: "Удалить из медиатеки"), role: .destructive) {
                    albumPendingDelete = nil
                    Task {
                        await session.removeAlbumFromLibrary(albumToDelete)
                        await loadArtistDetail(silent: true)
                    }
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {
                albumPendingDelete = nil
            }
        }
    }

    private func loadArtistDetail(silent: Bool = false) async {
        if !silent {
            isLoading = true
            loadErrorText = nil
        }
        do {
            let loaded = try await session.fetchArtistDetail(
                id: artist.id,
                artist: artist.name,
                source: activeSource
            )
            guard !Task.isCancelled else { return }
            detail = loaded
            loadErrorText = nil
            if !silent,
               fallbackToSearchOnEmpty,
               activeSource == "catalog",
               loaded.albums.isEmpty,
               loaded.songs.isEmpty,
               let fallback = onFallbackToSearch {
                isLoading = false
                dismiss()
                fallback(displayName)
                return
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            if !silent {
                loadErrorText = error.localizedDescription
            }
            if !silent,
               fallbackToSearchOnEmpty,
               activeSource == "catalog",
               let fallback = onFallbackToSearch {
                isLoading = false
                dismiss()
                fallback(displayName)
                return
            }
        }
        isLoading = false
    }

    private var fullDiscographyBanner: some View {
        Button {
            HapticsManager.tap()
            activeSource = "catalog"
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OLEDTheme.cyanICE)
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        AMRLocalization.string(
                            "artist.show_full_discography",
                            en: "Show Full Discography in Apple Music →",
                            ru: "Показать полную дискографию в Apple Music →"
                        )
                    )
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    if let det = detail, det.catalogAlbumCount > 0 {
                        let discSubText = AMRLocalization.isRussian
                            ? "В каталоге Apple Music: \(AMRLocalization.releasesCount(det.catalogAlbumCount))"
                            : "\(AMRLocalization.releasesCount(det.catalogAlbumCount)) available in Apple Music Catalog"
                        Text(discSubText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(OLEDTheme.secondaryText)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(OLEDTheme.secondaryText)
            }
            .padding(12)
            .background(OLEDTheme.cyanICE.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(OLEDTheme.cyanICE.opacity(0.28), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - PWA Header (`#library-artist-detail-pane`)

    private var pwaArtistHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    isCatalogView
                        ? AMRLocalization.string("artist.eyebrow.catalog", en: "APPLE MUSIC ARTIST", ru: "АРТИСТ APPLE MUSIC")
                        : AMRLocalization.string("artist.eyebrow.library", en: "LIBRARY ARTIST", ru: "АРТИСТ В МЕДИАТЕКЕ")
                )
                .font(.system(size: 11, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(isCatalogView ? OLEDTheme.cyanICE : OLEDTheme.secondaryText)

                Text(displayName)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(2)

                if !statsText.isEmpty {
                    Text(statsText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(OLEDTheme.secondaryText)
                }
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

                    // Artist Radio Pill (`#btn-radio-artist-detail`)
                    Button {
                        HapticsManager.transportAction()
                        Task { await session.createRadioFromArtist(displayName, id: detail?.id ?? artist.id) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(OLEDTheme.cyanICE)
                            Text(AMRLocalization.string("artist.radio_short", en: "Radio", ru: "Радио"))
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

                    // Switch Library <-> Apple Music Catalog Pill
                    if isCatalogView && isArtistInLibrary {
                        Button {
                            HapticsManager.tap()
                            activeSource = "library"
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "books.vertical")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(AMRLocalization.string("artist.in_library_btn", en: "In Library", ru: "В медиатеке"))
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

                    // Crimson Remove Artist Pill
                    if canModifyLibrary && isArtistInLibrary {
                        Button {
                            HapticsManager.tap()
                            showRemoveArtistConfirm = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "trash")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(AMRLocalization.string("artist.remove_from_lib", en: "Remove from Library", ru: "Удалить из медиатеки"))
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
            Text(
                isCatalogView
                    ? AMRLocalization.string("artist.albums_releases_caps", en: "ALBUMS & RELEASES", ru: "АЛЬБОМЫ И РЕЛИЗЫ")
                    : AMRLocalization.string("artist.albums_in_lib_caps", en: "ALBUMS IN LIBRARY", ru: "АЛЬБОМЫ В МЕДИАТЕКЕ")
            )
            .font(.system(size: 11.5, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(OLEDTheme.secondaryText)

            LazyVGrid(columns: cols, spacing: 16) {
                ForEach(albums, id: \.stableId) { album in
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

                            let subParts: [String] = {
                                var p: [String] = []
                                if let year = album.formattedReleaseYear, !year.isEmpty { p.append(year) }
                                if isCatalogView && (album.inLibrary == true || session.isAlbumInLibrary(album)) {
                                    p.append(AMRLocalization.string("common.in_lib_check", en: "✓ Library", ru: "✓ Медиатека"))
                                }
                                return p
                            }()
                            if !subParts.isEmpty {
                                Text(subParts.joined(separator: " • "))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(OLEDTheme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            Task { await session.playAlbum(album, source: isCatalogView ? "catalog" : "library") }
                        } label: {
                            Label(AMRLocalization.string("album.play", en: "Play Album", ru: "Слушать альбом"), systemImage: "play.fill")
                        }
                        if canModifyLibrary && (!isCatalogView || album.inLibrary == true) {
                            Button(role: .destructive) {
                                albumPendingDelete = album
                            } label: {
                                Label(AMRLocalization.string("album.remove_from_lib", en: "Remove from Library", ru: "Удалить из медиатеки"), systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    private var songsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(
                isCatalogView
                    ? AMRLocalization.string("artist.top_songs_caps", en: "TOP SONGS", ru: "ПОПУЛЯРНЫЕ ТРЕКИ")
                    : AMRLocalization.string("artist.songs_in_lib_caps", en: "TRACKS IN LIBRARY", ru: "ТРЕКИ В МЕДИАТЕКЕ")
            )
            .font(.system(size: 11.5, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(OLEDTheme.secondaryText)

            VStack(spacing: 0) {
                ForEach(Array(songs.enumerated()), id: \.offset) { idx, track in
                    TrackRowView(
                        session: session,
                        track: track,
                        showInlineLibraryAction: true,
                        forceLibrarySavedState: !isCatalogView,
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
