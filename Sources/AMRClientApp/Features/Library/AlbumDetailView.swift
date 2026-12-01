import AMRKit
import SwiftUI

/// Detailed Album view pushed when tapping an album from Home, Library, Artist Detail, Search, or Track Actions.
public struct AlbumDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openInlineBooklet) private var openInlineBooklet
    @Bindable var session: AMRSessionStore
    public let album: AlbumInfo
    public let isLibrarySource: Bool
    public var onLaunchSonicBridge: ((String) -> Void)?

    @State private var detail: AlbumInfo?
    @State private var sourceOverride: String?
    @State private var isLoading = true
    @State private var actionTrack: TrackInfo?
    @State private var activeSelectedAlbum: AlbumInfo?
    @State private var booklet: BookletInfo?
    @State private var showBooklet = false
    @State private var showRemoveAlbumConfirm = false

    public init(
        session: AMRSessionStore,
        album: AlbumInfo,
        isLibrarySource: Bool = false,
        onLaunchSonicBridge: ((String) -> Void)? = nil
    ) {
        self.session = session
        self.album = album
        self.isLibrarySource = isLibrarySource
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    private var activeSource: String? {
        sourceOverride ?? (isLibrarySource ? "library" : nil)
    }

    private var activeAlbum: AlbumInfo {
        detail ?? album
    }

    private var tracks: [TrackInfo] {
        detail?.tracks ?? album.tracks ?? []
    }

    private var isSavedInLibrary: Bool {
        session.isAlbumInLibrary(activeAlbum)
    }

    private var canModifyLibrary: Bool {
        session.deviceAuth?.allowLibraryModification ?? true
    }

    private var showPartialLibraryBanner: Bool {
        activeSource == "library"
            && activeAlbum.isLibraryView == true
            && activeAlbum.isCompleteInLibrary == false
            && (activeAlbum.catalogTrackCount ?? 0) > tracks.count
    }

    private var metadataLine: String {
        var parts: [String] = []
        if let genre = activeAlbum.genre, !genre.isEmpty {
            parts.append(genre)
        }
        if let year = activeAlbum.releaseDate, !year.isEmpty {
            parts.append(year)
        }
        let count = tracks.isEmpty ? (activeAlbum.trackCount ?? 0) : tracks.count
        if count > 0 {
            parts.append(
                AMRLocalization.format(
                    "album.track_count",
                    en: "%d tracks",
                    ru: "%d треков",
                    count
                )
            )
        }
        return parts.joined(separator: " • ")
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerCard

                if showPartialLibraryBanner, let catCount = activeAlbum.catalogTrackCount {
                    partialLibraryBanner(catalogCount: catCount)
                }

                if !activeAlbum.artist.isEmpty {
                    NavigationLink {
                        ArtistDetailView(
                            session: session,
                            artist: ArtistInfo(name: activeAlbum.artist),
                            onLaunchSonicBridge: onLaunchSonicBridge
                        )
                    } label: {
                        actionNavigationRow(
                            icon: "music.mic",
                            tint: OLEDTheme.primaryText,
                            title: AMRLocalization.format(
                                "album.open_artist",
                                en: "Artist Page: %@",
                                ru: "Страница артиста: %@",
                                activeAlbum.artist
                            )
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        HapticsManager.transportAction()
                        Task { await session.createRadioFromArtist(activeAlbum.artist) }
                    } label: {
                        actionNavigationRow(
                            icon: "dot.radiowaves.left.and.right",
                            tint: OLEDTheme.cyanICE,
                            title: AMRLocalization.format(
                                "album.artist_radio",
                                en: "Start Artist Radio: %@",
                                ru: "Радио по артисту: %@",
                                activeAlbum.artist
                            )
                        )
                    }
                    .buttonStyle(.plain)
                }

                tracklistSection
            }
            .padding(16)
        }
        .amrTabBarScrollClearance(extra: 16)
        .background(AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.24))
        .navigationTitle(activeAlbum.name.isEmpty ? album.name : activeAlbum.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: "\(album.id):\(album.name):\(activeSource ?? "default")") {
            isLoading = true
            async let detailFetch = try? session.fetchAlbumDetail(for: album, source: activeSource)
            async let bookletFetch = session.cachedOrFetchBooklet(
                albumId: album.id,
                album: album.name,
                artist: album.artist
            )
            if let fetched = await detailFetch {
                detail = fetched
            }
            let resolvedBooklet = await bookletFetch
            booklet = (resolvedBooklet?.isAvailable == true) ? resolvedBooklet : nil
            isLoading = false
        }
        .navigationDestination(item: $activeSelectedAlbum) { nextAlbum in
            AlbumDetailView(
                session: session,
                album: nextAlbum,
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .confirmationDialog(
            AMRLocalization.format("album.confirm_delete", en: "Remove album “%@” from your Music Library?", ru: "Удалить альбом «%@» из медиатеки Music?", activeAlbum.name),
            isPresented: $showRemoveAlbumConfirm,
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("album.remove_btn", en: "Remove Album", ru: "Удалить альбом"), role: .destructive) {
                Task {
                    await session.removeAlbumFromLibrary(activeAlbum)
                    dismiss()
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { activeSelectedAlbum = $0 },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .sheet(isPresented: $showBooklet) {
            BookletSheetView(booklet: booklet, transport: session.currentTransport, session: session)
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                ArtworkImageView(
                    artworkPath: activeAlbum.artwork,
                    transport: session.currentTransport,
                    cornerRadius: 16,
                    fallbackSymbol: "square.stack"
                )
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.28), radius: 14, y: 6)

                VStack(alignment: .leading, spacing: 6) {
                    Text(activeAlbum.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(OLEDTheme.primaryText)
                        .lineLimit(3)

                    Text(activeAlbum.artist)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(OLEDTheme.cyanICE)
                        .singleLineNoWrap()

                    if !metadataLine.isEmpty {
                        Text(metadataLine)
                            .font(.caption.monospaced())
                            .foregroundStyle(OLEDTheme.secondaryText)
                            .lineLimit(2)
                    }

                    if isSavedInLibrary {
                        Label(
                            AMRLocalization.string("album.in_library", en: "In Library", ru: "В медиатеке"),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(OLEDTheme.emerald)
                        .singleLineNoWrap(fixedHorizontal: true)
                    }
                }
            }

            WrappingPillsLayout(spacing: 8) {
                Button {
                    HapticsManager.transportAction()
                    Task {
                        await session.playAlbum(
                            activeAlbum,
                            tracks: tracks,
                            source: activeSource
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
                        await session.playAlbum(
                            activeAlbum,
                            tracks: tracks,
                            shuffle: true,
                            source: activeSource
                        )
                    }
                } label: {
                    Image(systemName: "shuffle")
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(.bordered)
                .tint(OLEDTheme.primaryText)

                if canModifyLibrary {
                    if !isSavedInLibrary || activeAlbum.isCompleteInLibrary == false {
                        Button {
                            HapticsManager.tap()
                            Task { await session.addAlbumToLibrary(activeAlbum, tracks: tracks) }
                        } label: {
                            Label(
                                AMRLocalization.string("album.add_lib", en: "Add", ru: "В медиатеку"),
                                systemImage: "plus"
                            )
                            .font(.subheadline.weight(.semibold))
                            .singleLineNoWrap(fixedHorizontal: true)
                        }
                        .buttonStyle(.bordered)
                        .tint(OLEDTheme.emerald)
                    }

                    if isSavedInLibrary {
                        Button(role: .destructive) {
                            HapticsManager.tap()
                            showRemoveAlbumConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(OLEDTheme.crimsonLive)
                        .accessibilityLabel(AMRLocalization.string("album.remove_btn", en: "Remove Album", ru: "Удалить альбом"))
                    }
                }

                if let booklet, booklet.isAvailable {
                    Button {
                        HapticsManager.tap()
                        if let openInlineBooklet {
                            openInlineBooklet(booklet)
                        } else {
                            showBooklet = true
                        }
                    } label: {
                        Label(AMRLocalization.string("booklet.short", en: "Booklet", ru: "Буклет"), systemImage: "book.pages")
                            .font(.subheadline.weight(.semibold))
                            .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .buttonStyle(.bordered)
                    .tint(OLEDTheme.primaryText)
                }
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

    private func partialLibraryBanner(catalogCount: Int) -> some View {
        HStack(spacing: 12) {
            Text(
                AMRLocalization.format(
                    "album.partial_library",
                    en: "%d of %d tracks in Library",
                    ru: "В медиатеке %d из %d треков",
                    tracks.count,
                    catalogCount
                )
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(OLEDTheme.primaryText)
            .singleLineNoWrap()

            Spacer(minLength: 8)

            Button {
                HapticsManager.tap()
                sourceOverride = "catalog"
            } label: {
                Text(
                    AMRLocalization.format(
                        "album.show_full",
                        en: "Full Album (%d)",
                        ru: "Полный альбом (%d)",
                        catalogCount
                    )
                )
                .font(.caption.weight(.bold))
                .foregroundStyle(OLEDTheme.cyanICE)
                .singleLineNoWrap(fixedHorizontal: true)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(OLEDTheme.cyanICE.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(OLEDTheme.cyanICE.opacity(0.28), lineWidth: 1)
        )
    }

    private func actionNavigationRow(icon: String, tint: Color, title: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(OLEDTheme.primaryText)
                .singleLineNoWrap()
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(OLEDTheme.tertiaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(OLEDTheme.surfaceBase, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var tracklistSection: some View {
        if isLoading && tracks.isEmpty {
            ProgressView()
                .tint(OLEDTheme.crimsonLive)
                .frame(maxWidth: .infinity, minHeight: 120)
        } else if tracks.isEmpty {
            Text(AMRLocalization.string("album.no_tracks", en: "No tracks returned by server.", ru: "Список треков пуст."))
                .font(.subheadline)
                .foregroundStyle(OLEDTheme.secondaryText)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
                    let isPlayingCurrent = session.playerStatus.track?.name == track.name
                        && session.playerStatus.track?.artist == track.artist
                    let savedTrack = session.isTrackInLibrary(track)
                    HStack(spacing: 12) {
                        Text(String(format: "%02d", idx + 1))
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(isPlayingCurrent ? OLEDTheme.emerald : OLEDTheme.tertiaryText)
                            .frame(width: 24)

                        Button {
                            HapticsManager.transportAction()
                            Task {
                                await session.playAlbum(
                                    activeAlbum,
                                    tracks: tracks,
                                    trackIndex: idx + 1,
                                    source: activeSource
                                )
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(track.name)
                                        .font(.subheadline.weight(isPlayingCurrent ? .bold : .medium))
                                        .foregroundStyle(OLEDTheme.primaryText)
                                        .lineLimit(1)
                                    if activeSource != "library" && savedTrack {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 10))
                                            .foregroundStyle(OLEDTheme.emerald)
                                    }
                                }
                                Text(track.artist)
                                    .font(.caption)
                                    .foregroundStyle(isPlayingCurrent ? OLEDTheme.emerald : OLEDTheme.secondaryText)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)

                        Text(track.formattedDuration)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(OLEDTheme.tertiaryText)

                        Button {
                            HapticsManager.tap()
                            actionTrack = track
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(OLEDTheme.secondaryText)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if idx < tracks.count - 1 {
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
