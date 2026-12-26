import AMRKit
import SwiftUI

/// Detailed Album view matching `AMRMac/Web` (`#playlist-detail-pane` in Album mode):
/// supports full Apple Music catalog tracklists (`source: "catalog"`), partial-library awareness
/// (`"4 of 18 tracks in Library"`), prominent Play & Shuffle row, compact secondary queue/library/booklet
/// strip, Digital Booklet PDF, and per-track swipe & context actions.
public struct AlbumDetailView: View {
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

                let trimmedAlbumArtist = activeAlbum.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                let lowerAlbumArtist = trimmedAlbumArtist.lowercased()
                let isGenericAlbumArtist = trimmedAlbumArtist.isEmpty
                    || trimmedAlbumArtist == "—"
                    || lowerAlbumArtist == "apple music"
                    || lowerAlbumArtist == "various artists"
                    || lowerAlbumArtist == "разные артисты"
                    || lowerAlbumArtist == "разные исполнители"

                if !isGenericAlbumArtist {
                    HStack(spacing: 10) {
                        NavigationLink {
                            ArtistDetailView(
                                session: session,
                                artist: ArtistInfo(name: trimmedAlbumArtist, artwork: activeAlbum.artwork),
                                initialSource: "catalog",
                                onLaunchSonicBridge: onLaunchSonicBridge
                            )
                        } label: {
                            compactContextPill(
                                icon: "music.mic",
                                tint: OLEDTheme.primaryText,
                                title: AMRLocalization.format("album.open_artist_short", en: "Artist: %@", ru: "Артист: %@", trimmedAlbumArtist)
                            )
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticsManager.transportAction()
                            Task { await session.createRadioFromArtist(trimmedAlbumArtist) }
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

    // MARK: - Compact Apple Music / OLED Header Card

    private var headerCard: some View {
        let artworkSize: CGFloat = 136
        let hasSecondaryRow = !tracks.isEmpty
            || (canModifyLibrary && !isCompleteInLibrary)
            || (booklet?.isAvailable == true)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                ArtworkImageView(
                    artworkPath: activeAlbum.artwork,
                    transport: session.currentTransport,
                    cornerRadius: 14,
                    fallbackSymbol: "square.stack"
                )
                .frame(width: artworkSize, height: artworkSize)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)

                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(AMRLocalization.string("album.eyebrow", en: "ALBUM", ru: "АЛЬБОМ"))
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(OLEDTheme.secondaryText)

                        Text(activeAlbum.name)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(OLEDTheme.primaryText)
                            .lineLimit(2)
                            .minimumScaleFactor(0.88)

                        if !metadataLine.isEmpty {
                            Text(metadataLine)
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(OLEDTheme.secondaryText)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    // Primary Row: PWA-sized Play & Shuffle capsules flush with bottom edge of artwork
                    HStack(spacing: 10) {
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
                            Image(systemName: "play.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Color.black)
                                .frame(maxWidth: 116)
                                .frame(height: 42)
                                .background(Color.white, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AMRLocalization.string("common.play", en: "Play", ru: "Слушать"))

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
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(OLEDTheme.primaryText)
                                .frame(maxWidth: 116)
                                .frame(height: 42)
                                .background(OLEDTheme.surfaceCard, in: Capsule())
                                .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AMRLocalization.string("common.shuffle", en: "Shuffle", ru: "Перемешать"))

                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: artworkSize)
            }

            // Secondary Row: Quiet compact utility strip (Next, Queue, Add, Booklet)
            if hasSecondaryRow {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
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
                                compactHeaderChip(
                                    icon: "text.line.first.and.arrowtriangle.forward",
                                    title: AMRLocalization.string("swipe.next", en: "Next", ru: "Далее")
                                )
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
                                compactHeaderChip(
                                    icon: "text.append",
                                    title: AMRLocalization.string("swipe.queue", en: "Queue", ru: "В очередь")
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        if canModifyLibrary && !isCompleteInLibrary {
                            Button {
                                HapticsManager.tap()
                                Task {
                                    await session.addAlbumToLibrary(activeAlbum, tracks: tracks)
                                    await reloadAlbumAndBooklet()
                                }
                            } label: {
                                let labelText = hasAnyTracksInLibrary
                                    ? AMRLocalization.string("album.add_full_short", en: "Full Album", ru: "Весь альбом")
                                    : AMRLocalization.string("swipe.library", en: "Library", ru: "В медиатеку")
                                compactHeaderChip(icon: "plus", title: labelText)
                            }
                            .buttonStyle(.plain)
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
                                compactHeaderChip(
                                    icon: "book",
                                    title: AMRLocalization.string("booklet.short_btn", en: "Booklet", ru: "Буклет")
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func compactHeaderChip(icon: String, title: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
        }
        .foregroundStyle(OLEDTheme.secondaryText)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(Color.white.opacity(0.05), in: Capsule())
        .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 0.8))
        .singleLineNoWrap(fixedHorizontal: true)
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

                    let isSavedTrack = trackIsSaved || activeSource == "library" || isCompleteInLibrary
                    AMRSwipeActionRow(
                        leadingPrimary: AMRSwipeRowAction(
                            systemImage: "text.line.first.and.arrowtriangle.forward",
                            title: AMRLocalization.string("swipe.next", en: "Next", ru: "Далее"),
                            tint: OLEDTheme.cyanICE
                        ) {
                            Task { await session.playNextInQueue(normalizedTrack) }
                        },
                        leadingSecondary: AMRSwipeRowAction(
                            systemImage: "text.append",
                            title: AMRLocalization.string("swipe.queue", en: "Queue", ru: "В очередь"),
                            tint: OLEDTheme.emerald
                        ) {
                            Task { await session.addTrackToQueue(normalizedTrack) }
                        },
                        trailingAction: canModifyLibrary ? AMRSwipeRowAction(
                            systemImage: isSavedTrack ? "trash" : "plus.circle",
                            title: isSavedTrack
                                ? AMRLocalization.string("common.delete", en: "Remove", ru: "Удалить")
                                : AMRLocalization.string("swipe.library", en: "Library", ru: "Медиатека"),
                            tint: isSavedTrack ? OLEDTheme.crimsonLive : OLEDTheme.brandPink
                        ) {
                            if isSavedTrack {
                                trackPendingRemoval = normalizedTrack
                            } else {
                                Task {
                                    await session.addToLibrary(normalizedTrack)
                                    await reloadAlbumAndBooklet()
                                }
                            }
                        } : nil
                    ) {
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
                    }
                    .amrTrackContextMenu(
                        track: normalizedTrack,
                        session: session,
                        onPlayNow: {
                            Task {
                                await session.playAlbum(
                                    activeAlbum,
                                    tracks: tracks,
                                    trackIndex: idx + 1,
                                    source: activeSource
                                )
                            }
                        },
                        onLaunchSonicBridge: onLaunchSonicBridge,
                        onMoreActions: {
                            var enriched = normalizedTrack
                            if enriched.artworkUrl.isEmpty { enriched.artworkUrl = activeAlbum.artwork }
                            actionTrack = enriched
                        }
                    )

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
