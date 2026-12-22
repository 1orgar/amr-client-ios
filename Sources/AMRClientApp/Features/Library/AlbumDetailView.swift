import AMRKit
import SwiftUI

/// Detailed Album view matching `AMRMac/Web` (`#playlist-detail-pane` in Album mode) 1:1:
/// supports full Apple Music catalog tracklists (`source: "catalog"`), partial-library awareness
/// (`"4 of 18 tracks in Library"`), solid white Play pill, Shuffle pill, Add Full Album,
/// Remove from Library, Digital Booklet PDF, and per-track library badges & inline Add/Delete controls.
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
    @State private var loadErrorText: String?
    @State private var actionTrack: TrackInfo?
    @State private var activeSelectedAlbum: AlbumInfo?
    @State private var trackPendingRemoval: TrackInfo?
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

    private var activeSource: String {
        sourceOverride ?? (isLibrarySource ? "library" : "catalog")
    }

    private var activeAlbum: AlbumInfo {
        detail ?? album
    }

    private var tracks: [TrackInfo] {
        detail?.tracks ?? album.tracks ?? []
    }

    private var libraryTrackCount: Int {
        if let explicit = activeAlbum.libraryTrackCount, explicit > 0 {
            return explicit
        }
        let localInList = tracks.filter { $0.isLocal == true || session.isTrackInLibrary($0) }.count
        return localInList
    }

    private var catalogTrackCount: Int {
        max(activeAlbum.catalogTrackCount ?? 0, activeAlbum.trackCount ?? 0, tracks.count)
    }

    private var hasAnyTracksInLibrary: Bool {
        activeAlbum.inLibrary == true
            || libraryTrackCount > 0
            || session.isAlbumInLibrary(activeAlbum)
    }

    private var isCompleteInLibrary: Bool {
        if let explicit = activeAlbum.isCompleteInLibrary {
            return explicit
        }
        if catalogTrackCount > 0 && libraryTrackCount >= catalogTrackCount {
            return true
        }
        return false
    }

    private var canModifyLibrary: Bool {
        session.deviceAuth?.allowLibraryModification ?? true
    }

    private var showPartialLibraryBanner: Bool {
        activeSource == "library"
            && activeAlbum.isLibraryView == true
            && !isCompleteInLibrary
            && catalogTrackCount > tracks.count
    }

    private var metadataLine: String {
        var parts: [String] = []
        if !activeAlbum.artist.isEmpty {
            parts.append(activeAlbum.artist)
        }
        if let year = activeAlbum.formattedReleaseYear, !year.isEmpty {
            parts.append(year)
        }
        let displayCount = tracks.isEmpty ? (activeAlbum.trackCount ?? 0) : tracks.count
        if displayCount > 0 {
            parts.append(AMRLocalization.tracksCount(displayCount))
        }
        if !isCompleteInLibrary,
           activeAlbum.isLibraryView != true,
           libraryTrackCount > 0,
           catalogTrackCount > libraryTrackCount {
            if AMRLocalization.isRussian {
                let word = AMRLocalization.ruGenitiveTracksWord(forTotal: catalogTrackCount)
                parts.append("\(libraryTrackCount) из \(catalogTrackCount) \(word) в медиатеке")
            } else {
                let word = catalogTrackCount == 1 ? "track" : "tracks"
                parts.append("\(libraryTrackCount) of \(catalogTrackCount) \(word) in Library")
            }
        }
        return parts.joined(separator: " • ")
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerCard

                if showPartialLibraryBanner {
                    partialLibraryBanner(catalogCount: catalogTrackCount)
                }

                if !activeAlbum.artist.isEmpty {
                    HStack(spacing: 10) {
                        NavigationLink {
                            ArtistDetailView(
                                session: session,
                                artist: ArtistInfo(name: activeAlbum.artist, artwork: activeAlbum.artwork),
                                initialSource: "catalog",
                                onLaunchSonicBridge: onLaunchSonicBridge
                            )
                        } label: {
                            compactContextPill(
                                icon: "music.mic",
                                tint: OLEDTheme.primaryText,
                                title: AMRLocalization.format("album.open_artist_short", en: "Artist: %@", ru: "Артист: %@", activeAlbum.artist)
                            )
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticsManager.transportAction()
                            Task { await session.createRadioFromArtist(activeAlbum.artist) }
                        } label: {
                            compactContextPill(
                                icon: "dot.radiowaves.left.and.right",
                                tint: OLEDTheme.cyanICE,
                                title: AMRLocalization.string("artist.radio", en: "Artist Radio", ru: "Радио по артисту")
                            )
                        }
                        .buttonStyle(.plain)
                    }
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
        .task(id: "\(album.id):\(album.name):\(activeSource)") {
            await reloadAlbumAndBooklet()
        }
        .navigationDestination(item: $activeSelectedAlbum) { nextAlbum in
            AlbumDetailView(
                session: session,
                album: nextAlbum,
                onLaunchSonicBridge: onLaunchSonicBridge
            )
        }
        .confirmationDialog(
            AMRLocalization.format("album.confirm_delete", en: "Remove album “%@” from your Apple Music Library?", ru: "Удалить альбом «%@» из медиатеки Apple Music?", activeAlbum.name),
            isPresented: $showRemoveAlbumConfirm,
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("album.remove_btn", en: "Remove from Library", ru: "Удалить из медиатеки"), role: .destructive) {
                Task {
                    await session.removeAlbumFromLibrary(activeAlbum)
                    dismiss()
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
        }
        .confirmationDialog(
            AMRLocalization.format(
                "track.confirm_delete",
                en: "Remove “%@” from your Apple Music Library?",
                ru: "Удалить «%@» из медиатеки Apple Music?",
                trackPendingRemoval?.name ?? ""
            ),
            isPresented: Binding(
                get: { trackPendingRemoval != nil },
                set: { if !$0 { trackPendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("track.confirm_remove_btn", en: "Remove from Library", ru: "Удалить из медиатеки"), role: .destructive) {
                if let target = trackPendingRemoval {
                    trackPendingRemoval = nil
                    Task {
                        await session.removeFromLibrary(target)
                        await reloadAlbumAndBooklet()
                    }
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {
                trackPendingRemoval = nil
            }
        }
        .sheet(item: $actionTrack) { track in
            TrackActionsSheetView(
                session: session,
                track: track,
                onNavigateToAlbum: { next in
                    if next.name.caseInsensitiveCompare(activeAlbum.name) != .orderedSame {
                        activeSelectedAlbum = next
                    }
                },
                onLaunchSonicBridge: onLaunchSonicBridge
            )
            .environment(\.openInlineBooklet, nil)
        }
        .sheet(isPresented: $showBooklet) {
            BookletSheetView(booklet: booklet, transport: session.currentTransport, session: session)
                .environment(\.openInlineBooklet, nil)
        }
    }

    private func reloadAlbumAndBooklet() async {
        isLoading = true
        loadErrorText = nil
        let resolvedId = (album.catalogAlbumId?.isEmpty == false ? album.catalogAlbumId : nil) ?? album.id
        async let bookletFetch = session.cachedOrFetchBooklet(
            albumId: resolvedId,
            album: album.name,
            artist: album.artist
        )
        do {
            let fetched = try await session.fetchAlbumDetail(for: album, source: activeSource)
            guard !Task.isCancelled else { return }
            detail = fetched
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            loadErrorText = error.localizedDescription
        }
        let resolvedBooklet = await bookletFetch
        guard !Task.isCancelled else { return }
        booklet = (resolvedBooklet?.isAvailable == true) ? resolvedBooklet : nil
        isLoading = false
    }

    // MARK: - PWA Header Card

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(AMRLocalization.string("album.eyebrow", en: "ALBUM", ru: "АЛЬБОМ"))
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(OLEDTheme.secondaryText)

                Text(activeAlbum.name)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(2)

                if !metadataLine.isEmpty {
                    Text(metadataLine)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .lineLimit(2)
                }
            }

            HStack(alignment: .top, spacing: 14) {
                ArtworkImageView(
                    artworkPath: activeAlbum.artwork,
                    transport: session.currentTransport,
                    cornerRadius: 12,
                    fallbackSymbol: "square.stack"
                )
                .frame(width: 104, height: 104)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)

                WrappingPillsLayout(spacing: 8) {
                    // 1. Primary Solid White Play Pill (`#btn-play-playlist`)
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

                    // 2. Shuffle Pill (`#btn-shuffle-playlist`)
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

                    // 2b & 2c. Bulk Queue Actions (`#btn-detail-play-next`, `#btn-detail-add-queue`)
                    if !tracks.isEmpty {
                        Button {
                            HapticsManager.transportAction()
                            let enriched = tracks.map { t -> TrackInfo in
                                var copy = t
                                if copy.artist.isEmpty { copy.artist = activeAlbum.artist }
                                if copy.album.isEmpty { copy.album = activeAlbum.name }
                                if copy.artworkUrl.isEmpty { copy.artworkUrl = activeAlbum.artwork }
                                return copy
                            }
                            Task { await session.playTracksNext(enriched, title: activeAlbum.name) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "text.line.first.and.arrowtriangle.forward")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(AMRLocalization.string("detail.play_next", en: "Play Next", ru: "Включить далее"))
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

                        Button {
                            HapticsManager.tap()
                            let enriched = tracks.map { t -> TrackInfo in
                                var copy = t
                                if copy.artist.isEmpty { copy.artist = activeAlbum.artist }
                                if copy.album.isEmpty { copy.album = activeAlbum.name }
                                if copy.artworkUrl.isEmpty { copy.artworkUrl = activeAlbum.artwork }
                                return copy
                            }
                            Task { await session.addTracksToQueue(enriched, title: activeAlbum.name) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "text.append")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(AMRLocalization.string("detail.add_queue", en: "Add to Queue", ru: "В очередь"))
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

                    // 3. Add to Library / Add Full Album (`#btn-add-playlist-library`)
                    if canModifyLibrary && !isCompleteInLibrary {
                        Button {
                            HapticsManager.tap()
                            Task {
                                await session.addAlbumToLibrary(activeAlbum, tracks: tracks)
                                await reloadAlbumAndBooklet()
                            }
                        } label: {
                            let labelText = hasAnyTracksInLibrary
                                ? AMRLocalization.string("album.add_full", en: "Add Full Album", ru: "Добавить весь альбом")
                                : AMRLocalization.string("album.add_lib", en: "Add to Library", ru: "В медиатеку")
                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                    .font(.system(size: 12, weight: .bold))
                                Text(labelText)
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

                    // 4. Remove from Library (`#btn-remove-detail-library`)
                    if canModifyLibrary && hasAnyTracksInLibrary {
                        Button {
                            HapticsManager.tap()
                            showRemoveAlbumConfirm = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "trash")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(AMRLocalization.string("album.remove_from_lib", en: "Remove from Library", ru: "Удалить из медиатеки"))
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

                    // 5. Booklet PDF (`#btn-detail-booklet`)
                    if let booklet, booklet.isAvailable {
                        Button {
                            HapticsManager.tap()
                            if let openInlineBooklet {
                                openInlineBooklet(booklet)
                            } else {
                                showBooklet = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "book")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(AMRLocalization.string("booklet.pdf_btn", en: "Booklet PDF", ru: "Буклет PDF"))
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
                }
            }
        }
    }

    private func partialLibraryBanner(catalogCount: Int) -> some View {
        let partialText: String = {
            if AMRLocalization.isRussian {
                let word = AMRLocalization.ruGenitiveTracksWord(forTotal: catalogCount)
                return "В медиатеке сохранено \(tracks.count) из \(catalogCount) \(word)"
            }
            let word = catalogCount == 1 ? "track" : "tracks"
            return "\(tracks.count) of \(catalogCount) \(word) saved in Library"
        }()

        return HStack(spacing: 12) {
            Text(partialText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(OLEDTheme.primaryText)
                .lineLimit(2)

            Spacer(minLength: 8)

            Button {
                HapticsManager.tap()
                sourceOverride = "catalog"
            } label: {
                Text(
                    AMRLocalization.format(
                        "album.show_full",
                        en: "Show Full Album (%d) →",
                        ru: "Показать полный альбом (%d) →",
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

    private func compactContextPill(icon: String, tint: Color, title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(OLEDTheme.primaryText)
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(OLEDTheme.tertiaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(OLEDTheme.surfaceCard, in: Capsule())
        .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
    }

    // MARK: - Tracklist

    @ViewBuilder
    private var tracklistSection: some View {
        if isLoading && tracks.isEmpty {
            ProgressView()
                .tint(.white)
                .frame(maxWidth: .infinity, minHeight: 140)
        } else if tracks.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(
                    loadErrorText
                        ?? AMRLocalization.string("album.no_tracks", en: "No tracks returned by server.", ru: "Список треков пуст.")
                )
                .font(.subheadline)
                .foregroundStyle(loadErrorText != nil ? OLEDTheme.amberWarn : OLEDTheme.secondaryText)

                if loadErrorText != nil {
                    Button {
                        HapticsManager.tap()
                        Task { await reloadAlbumAndBooklet() }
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
            .padding(.vertical, 16)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
                    let resolvedTrackArtist = track.artist.isEmpty ? activeAlbum.artist : track.artist
                    let normalizedTrack: TrackInfo = {
                        var copy = track
                        if copy.artist.isEmpty { copy.artist = resolvedTrackArtist }
                        if copy.album.isEmpty { copy.album = activeAlbum.name }
                        return copy
                    }()
                    let isPlayingCurrent = session.isCurrentTrack(normalizedTrack)
                    let trackIsSaved = (track.isLocal == true) || session.isTrackInLibrary(normalizedTrack)
                    let showSavedBadge = trackIsSaved && activeSource != "library" && !isCompleteInLibrary

                    HStack(spacing: 10) {
                        Group {
                            if isPlayingCurrent {
                                Image(systemName: "waveform")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(OLEDTheme.emerald)
                            } else {
                                Text(verbatim: String(format: "%d", idx + 1))
                                    .font(.caption.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(OLEDTheme.tertiaryText)
                            }
                        }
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
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(track.name)
                                        .font(.subheadline.weight(isPlayingCurrent ? .bold : .medium))
                                        .foregroundStyle(OLEDTheme.primaryText)
                                        .lineLimit(1)

                                    if showSavedBadge {
                                        Text(AMRLocalization.string("album.track_in_lib_badge", en: "✓ In Library", ru: "✓ В медиатеке"))
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(OLEDTheme.emerald)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(OLEDTheme.emerald.opacity(0.14), in: Capsule())
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                }

                                Text(track.artist.isEmpty ? activeAlbum.artist : track.artist)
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

                        if canModifyLibrary {
                            if trackIsSaved || activeSource == "library" || isCompleteInLibrary {
                                Button {
                                    HapticsManager.tap()
                                    trackPendingRemoval = normalizedTrack
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(OLEDTheme.tertiaryText)
                                        .frame(width: 36, height: 40)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(AMRLocalization.string("track.action.remove_lib", en: "Remove Track from Library", ru: "Удалить трек из медиатеки"))
                            } else {
                                Button {
                                    HapticsManager.tap()
                                    Task {
                                        await session.addToLibrary(normalizedTrack)
                                        await reloadAlbumAndBooklet()
                                    }
                                } label: {
                                    Image(systemName: "plus.circle")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(OLEDTheme.secondaryText)
                                        .frame(width: 36, height: 40)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(AMRLocalization.string("track.action.add_lib", en: "Add Track to Library", ru: "Добавить трек в медиатеку"))
                            }
                        }

                        Button {
                            HapticsManager.tap()
                            var enriched = normalizedTrack
                            if enriched.artworkUrl.isEmpty { enriched.artworkUrl = activeAlbum.artwork }
                            actionTrack = enriched
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(OLEDTheme.secondaryText)
                                .frame(width: 38, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AMRLocalization.string("track.actions.title", en: "Track Actions", ru: "Действия с треком"))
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
