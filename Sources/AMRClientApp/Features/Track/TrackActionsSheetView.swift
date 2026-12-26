import AMRKit
import SwiftUI

/// Comprehensive Track Actions (`•••`) modal matching PWA `#station-picker-modal` 1:1 in option order
/// plus `AMRMac`'s native Queue actions (`queue_play_next`, `queue_add`) and `Save to New Playlist`.
public struct TrackActionsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openInlineBooklet) private var openInlineBooklet
    @Bindable var session: AMRSessionStore
    public let track: TrackInfo
    public var onNavigateToAlbum: ((AlbumInfo) -> Void)?
    public var onLaunchSonicBridge: ((String) -> Void)?

    @State private var resolvedAlbum: AlbumInfo?
    @State private var showAlbumSheet = false
    @State private var showArtistSheet = false
    @State private var showDeleteTrackConfirm = false
    @State private var showNewPlaylistAlert = false
    @State private var newPlaylistName = ""
    @State private var availableBooklet: BookletInfo?
    @State private var presentedBooklet: BookletInfo?
    @State private var showSleepTimer = false
    @State private var isWorking = false

    public init(
        session: AMRSessionStore,
        track: TrackInfo,
        onNavigateToAlbum: ((AlbumInfo) -> Void)? = nil,
        onLaunchSonicBridge: ((String) -> Void)? = nil
    ) {
        self.session = session
        self.track = track
        self.onNavigateToAlbum = onNavigateToAlbum
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    private var canModifyLibrary: Bool {
        session.deviceAuth?.allowLibraryModification ?? true
    }

    private var inLibrary: Bool {
        session.isTrackInLibrary(track)
    }

    private var cleanAlbumName: String {
        track.album.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var cleanArtistName: String {
        track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ViewBuilder
    private var quickActionTilesRow: some View {
        let isCurrent = session.isCurrentTrack(track)
        let upcomingIdx = session.upcomingQueueIndex(for: track)

        HStack(spacing: 8) {
            if isCurrent {
                let armed = session.stopAfterCurrent
                quickActionTile(
                    icon: armed ? "stop.circle.fill" : "stop.circle",
                    title: AMRLocalization.string("queue.stop_after_short", en: "Stop After", ru: "После трека"),
                    tint: armed ? OLEDTheme.amberWarn : OLEDTheme.primaryText,
                    highlighted: armed
                ) {
                    HapticsManager.transportAction()
                    Task {
                        await session.toggleStopAfterCurrent()
                        dismiss()
                    }
                }

                let sleepActive = session.sleepTimerMode.isActive
                quickActionTile(
                    icon: sleepActive ? "moon.zzz.fill" : "moon.zzz",
                    title: AMRLocalization.string("sleep.short", en: "Sleep", ru: "Таймер"),
                    tint: sleepActive ? OLEDTheme.amberWarn : OLEDTheme.cyanICE,
                    highlighted: sleepActive
                ) {
                    HapticsManager.tap()
                    showSleepTimer = true
                }
            } else {
                if upcomingIdx != 0 {
                    quickActionTile(
                        icon: "text.line.first.and.arrowtriangle.forward",
                        title: AMRLocalization.string("swipe.next", en: "Next", ru: "Далее"),
                        tint: OLEDTheme.cyanICE
                    ) {
                        HapticsManager.transportAction()
                        Task {
                            await session.playNextInQueue(track)
                            dismiss()
                        }
                    }
                }

                if upcomingIdx == nil {
                    quickActionTile(
                        icon: "text.append",
                        title: AMRLocalization.string("swipe.queue", en: "Queue", ru: "В очередь"),
                        tint: OLEDTheme.primaryText
                    ) {
                        HapticsManager.tap()
                        Task {
                            await session.addTrackToQueue(track)
                            dismiss()
                        }
                    }
                }
            }

            if canModifyLibrary && !track.name.isEmpty {
                quickActionTile(
                    icon: inLibrary ? "trash" : "plus.circle",
                    title: inLibrary
                        ? AMRLocalization.string("common.delete", en: "Remove", ru: "Удалить")
                        : AMRLocalization.string("swipe.library", en: "Library", ru: "В медиатеку"),
                    tint: inLibrary ? OLEDTheme.crimsonLive : OLEDTheme.emerald
                ) {
                    HapticsManager.tap()
                    if inLibrary {
                        showDeleteTrackConfirm = true
                    } else {
                        Task {
                            await session.addToLibrary(track)
                            dismiss()
                        }
                    }
                }
            }

            if availableBooklet?.isAvailable == true {
                quickActionTile(
                    icon: "book.pages",
                    title: AMRLocalization.string("booklet.short_btn", en: "Booklet", ru: "Буклет"),
                    tint: OLEDTheme.crimsonLive
                ) {
                    openBooklet()
                }
            }
        }
    }

    private func quickActionTile(
        icon: String,
        title: String,
        tint: Color,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(highlighted ? tint : OLEDTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(
                highlighted ? tint.opacity(0.14) : OLEDTheme.surfaceCard,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(highlighted ? tint.opacity(0.4) : OLEDTheme.hairlineBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var navigationAndPlaylistCard: some View {
        let hasArtist = !cleanArtistName.isEmpty
        let hasAlbum = !cleanAlbumName.isEmpty
        let hasCreatePl = canModifyLibrary && !track.name.isEmpty

        if hasArtist || hasAlbum || hasCreatePl {
            VStack(spacing: 0) {
                if hasArtist {
                    actionRow(
                        icon: "music.mic",
                        tint: OLEDTheme.cyanICE,
                        title: AMRLocalization.string("track.action.go_catalog_artist", en: "Go to Artist", ru: "Перейти к артисту"),
                        subtitle: cleanArtistName
                    ) {
                        HapticsManager.tap()
                        showArtistSheet = true
                    }
                    if hasAlbum || hasCreatePl {
                        Divider().background(OLEDTheme.hairlineBorder)
                    }
                }

                if hasAlbum {
                    actionRow(
                        icon: "opticaldisc",
                        tint: OLEDTheme.primaryText,
                        title: AMRLocalization.string("track.action.go_album", en: "Go to Album", ru: "Перейти к альбому"),
                        subtitle: cleanAlbumName
                    ) {
                        openAlbum()
                    }
                    if hasCreatePl {
                        Divider().background(OLEDTheme.hairlineBorder)
                    }
                }

                if hasCreatePl {
                    actionRow(
                        icon: "music.badge.plus",
                        tint: OLEDTheme.primaryText,
                        title: AMRLocalization.string("track.action.new_playlist", en: "Create Playlist with Track…", ru: "Создать плейлист с треком…"),
                        subtitle: AMRLocalization.string("track.action.new_playlist_sub", en: "Save as a new playlist in Apple Music", ru: "Сохранить новый плейлист в медиатеке")
                    ) {
                        HapticsManager.tap()
                        newPlaylistName = track.name
                        showNewPlaylistAlert = true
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

    @ViewBuilder
    private var discoveryActionRows: some View {
        if session.isAICuratorEnabled {
            actionRow(
                icon: "sparkles",
                tint: OLEDTheme.crimsonLive,
                title: AMRLocalization.string("track.action.ai_vibe", en: "AI Mix by Track Vibe", ru: "ИИ-подбор по вайбу трека"),
                subtitle: AMRLocalization.string("track.action.ai_vibe_sub", en: "Apple Neural Engine semantic wave", ru: "Семантическая волна по атмосфере")
            ) {
                triggerAIVibe()
            }
            Divider().background(OLEDTheme.hairlineBorder)

            if onLaunchSonicBridge != nil {
                actionRow(
                    icon: "point.topleft.down.curvedto.point.bottomright.up",
                    tint: OLEDTheme.cyanICE,
                    title: AMRLocalization.string("track.action.sonic_bridge", en: "Sonic Bridge from Track", ru: "Sonic Bridge от этого трека"),
                    subtitle: "\(track.artist) — \(track.name) → …"
                ) {
                    launchBridge()
                }
                Divider().background(OLEDTheme.hairlineBorder)
            }
        }

        actionRow(
            icon: "dot.radiowaves.left.and.right",
            tint: OLEDTheme.emerald,
            title: AMRLocalization.string("track.action.radio_track", en: "Create Radio from Track", ru: "Создать радио по треку"),
            subtitle: track.name
        ) {
            HapticsManager.transportAction()
            Task {
                await session.createRadioFromTrack(track)
                dismiss()
            }
        }

        if !cleanArtistName.isEmpty {
            Divider().background(OLEDTheme.hairlineBorder)
            actionRow(
                icon: "person.wave.2",
                tint: OLEDTheme.emerald,
                title: AMRLocalization.string("track.action.radio_artist", en: "Create Radio from Artist", ru: "Создать радио по артисту"),
                subtitle: cleanArtistName
            ) {
                HapticsManager.transportAction()
                Task {
                    await session.createRadioFromArtist(cleanArtistName)
                    dismiss()
                }
            }
        }
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    trackBannerCard

                    quickActionTilesRow

                    navigationAndPlaylistCard

                    VStack(spacing: 0) {
                        discoveryActionRows
                    }
                    .background(OLEDTheme.surfaceBase, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                    )
                }
                .padding(16)
            }
            .background(OLEDTheme.canvasBackground.ignoresSafeArea())
            .navigationTitle(AMRLocalization.string("track.actions.title", en: "Track Actions", ru: "Действия с треком"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")) {
                        dismiss()
                    }
                }
            }
            .overlay {
                if isWorking {
                    ZStack {
                        Color.black.opacity(0.45).ignoresSafeArea()
                        ProgressView().tint(OLEDTheme.crimsonLive)
                    }
                }
            }
            .confirmationDialog(
                AMRLocalization.format("track.confirm_delete", en: "Remove “%@” from your Apple Music Library?", ru: "Удалить «%@» из медиатеки Apple Music?", track.name),
                isPresented: $showDeleteTrackConfirm,
                titleVisibility: .visible
            ) {
                Button(AMRLocalization.string("track.confirm_remove_btn", en: "Remove from Library", ru: "Удалить из медиатеки"), role: .destructive) {
                    Task {
                        await session.removeFromLibrary(track)
                        dismiss()
                    }
                }
                Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
            }
            .alert(
                AMRLocalization.string("playlist.create_title", en: "New Playlist", ru: "Новый плейлист"),
                isPresented: $showNewPlaylistAlert
            ) {
                TextField(
                    AMRLocalization.string("queue.save_placeholder", en: "Playlist name", ru: "Название плейлиста"),
                    text: $newPlaylistName
                )
                Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
                Button(AMRLocalization.string("common.save", en: "Save", ru: "Сохранить")) {
                    let chosenName = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !chosenName.isEmpty else { return }
                    Task {
                        session.bannerError = nil
                        await session.savePlaylistToLibrary(name: chosenName, tracks: [track])
                        if session.bannerError == nil {
                            session.toastMessage = AMRLocalization.format("library.created_playlist", en: "Created playlist “%@”", ru: "Создан плейлист «%@»", chosenName)
                            dismiss()
                        }
                    }
                }
            }
            .sheet(isPresented: $showAlbumSheet) {
                if let resolvedAlbum {
                    NavigationStack {
                        AlbumDetailView(
                            session: session,
                            album: resolvedAlbum,
                            onLaunchSonicBridge: onLaunchSonicBridge.map { callback in
                                { seed in
                                    showAlbumSheet = false
                                    dismiss()
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(360))
                                        callback(seed)
                                    }
                                }
                            }
                        )
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")) {
                                    showAlbumSheet = false
                                }
                            }
                        }
                    }
                    .environment(\.openInlineBooklet, nil)
                    .amrModalToastOverlay(session: session)
                }
            }
            .sheet(isPresented: $showArtistSheet) {
                NavigationStack {
                    ArtistDetailView(
                        session: session,
                        artist: ArtistInfo(name: cleanArtistName, artwork: track.resolvedArtworkPath),
                        initialSource: "catalog",
                        onLaunchSonicBridge: onLaunchSonicBridge.map { callback in
                            { seed in
                                showArtistSheet = false
                                dismiss()
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(360))
                                    callback(seed)
                                }
                            }
                        }
                    )
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(AMRLocalization.string("common.close", en: "Close", ru: "Закрыть")) {
                                showArtistSheet = false
                            }
                        }
                    }
                }
                .environment(\.openInlineBooklet, nil)
                .amrModalToastOverlay(session: session)
            }
            .sheet(isPresented: $showSleepTimer) {
            SleepTimerSheetView(session: session)
        }
        .sheet(item: $presentedBooklet) { booklet in
                BookletSheetView(booklet: booklet, transport: session.currentTransport, session: session)
                    .environment(\.openInlineBooklet, nil)
            }
            .task(id: "\(track.id)-\(track.album)-\(track.extractedCatalogAlbumId ?? "")") {
                availableBooklet = nil
                guard !cleanAlbumName.isEmpty else { return }
                if let current = session.currentTrackBooklet,
                   current.isAvailable,
                   (track.id == session.playerStatus.track?.id ||
                    (cleanAlbumName.caseInsensitiveCompare(session.playerStatus.track?.album ?? "") == .orderedSame &&
                     (cleanArtistName.isEmpty ||
                      cleanArtistName.caseInsensitiveCompare(session.playerStatus.track?.artist ?? "") == .orderedSame))) {
                    availableBooklet = current
                    return
                }
                let fetched = await session.cachedOrFetchBooklet(
                    albumId: track.extractedCatalogAlbumId,
                    album: cleanAlbumName,
                    artist: cleanArtistName,
                    trackName: track.name
                )
                guard !Task.isCancelled else { return }
                availableBooklet = (fetched?.isAvailable == true) ? fetched : nil
            }
        }
        .amrModalToastOverlay(session: session)
    }

    private var trackBannerCard: some View {
        HStack(spacing: 12) {
            ArtworkImageView(
                artworkPath: track.resolvedArtworkPath,
                transport: session.currentTransport,
                cornerRadius: 10,
                trackSignature: track.canonicalTrackSignature
            )
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 3) {
                Text(track.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(1)
                Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " • "))
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer()
        }
        .padding(12)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private func actionRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OLEDTheme.primaryText)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption2.bold())
                    .foregroundStyle(OLEDTheme.tertiaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openAlbum() {
        HapticsManager.tap()
        let stub = AlbumInfo(
            id: track.extractedCatalogAlbumId ?? "",
            name: cleanAlbumName,
            artist: cleanArtistName,
            artwork: track.resolvedArtworkPath
        )
        if let onNavigateToAlbum {
            dismiss()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(360))
                onNavigateToAlbum(stub)
            }
        } else {
            resolvedAlbum = stub
            showAlbumSheet = true
        }
    }

    private func openBooklet() {
        HapticsManager.tap()
        if let availableBooklet, availableBooklet.isAvailable {
            presentBooklet(availableBooklet)
            return
        }
        isWorking = true
        Task {
            defer { isWorking = false }
            let fetched = await session.cachedOrFetchBooklet(
                albumId: track.extractedCatalogAlbumId,
                album: cleanAlbumName,
                artist: cleanArtistName,
                trackName: track.name
            )
            if let fetched, fetched.isAvailable {
                presentBooklet(fetched)
            }
        }
    }

    private func presentBooklet(_ booklet: BookletInfo) {
        if let openInlineBooklet {
            dismiss()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(360))
                openInlineBooklet(booklet)
            }
        } else {
            presentedBooklet = booklet
        }
    }

    private func triggerAIVibe() {
        HapticsManager.transportAction()
        isWorking = true
        Task {
            defer { isWorking = false }
            _ = try? await session.curateAIFromTrack(track, autoPlay: true)
            dismiss()
        }
    }

    private func launchBridge() {
        HapticsManager.tap()
        let seed = [cleanArtistName, track.name].filter { !$0.isEmpty }.joined(separator: " — ")
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(360))
            onLaunchSonicBridge?(seed)
        }
    }
}
