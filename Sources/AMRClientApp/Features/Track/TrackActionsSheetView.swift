import AMRKit
import SwiftUI

/// Comprehensive Track Actions (`•••`) modal matching AMR's track inspector:
/// Go to Album, Go to Artist, Digital Booklet, AI Vibe Mix, Sonic Bridge, Create Track/Artist Radio, and Library Add/Remove.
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
    @State private var showDeleteConfirm = false
    @State private var availableBooklet: BookletInfo?
    @State private var presentedBooklet: BookletInfo?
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

    private var inLibrary: Bool {
        session.isTrackInLibrary(track)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    trackBannerCard

                    VStack(spacing: 0) {
                        actionRow(
                            icon: "opticaldisc",
                            tint: OLEDTheme.primaryText,
                            title: AMRLocalization.string("track.action.go_album", en: "Go to Album", ru: "Перейти к альбому"),
                            subtitle: track.album.isEmpty ? "—" : track.album
                        ) {
                            openAlbum()
                        }

                        if !track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Divider().background(OLEDTheme.hairlineBorder)

                            actionRow(
                                icon: "music.mic",
                                tint: OLEDTheme.primaryText,
                                title: AMRLocalization.string("track.action.go_artist", en: "Go to Artist in Library", ru: "Перейти к артисту в медиатеке"),
                                subtitle: track.artist
                            ) {
                                HapticsManager.tap()
                                showArtistSheet = true
                            }
                        }

                        if availableBooklet?.isAvailable == true {
                            Divider().background(OLEDTheme.hairlineBorder)

                            actionRow(
                                icon: "book.pages",
                                tint: OLEDTheme.cyanICE,
                                title: AMRLocalization.string("track.action.booklet", en: "Digital Booklet", ru: "Цифровой буклет"),
                                subtitle: AMRLocalization.string("track.action.booklet_sub", en: "Liner notes & session credits", ru: "Примечания к изданию и кредиты")
                            ) {
                                openBooklet()
                            }
                        }

                        Divider().background(OLEDTheme.hairlineBorder)

                        actionRow(
                            icon: "sparkles",
                            tint: OLEDTheme.crimsonLive,
                            title: AMRLocalization.string("track.action.ai_vibe", en: "AI Mix by Track Vibe", ru: "ИИ-подбор по вайбу трека"),
                            subtitle: AMRLocalization.string("track.action.ai_vibe_sub", en: "Apple Neural Engine semantic wave", ru: "Семантическая волна по атмосфере")
                        ) {
                            triggerAIVibe()
                        }

                        Divider().background(OLEDTheme.hairlineBorder)

                        actionRow(
                            icon: "point.topleft.down.curvedto.point.bottomright.up",
                            tint: OLEDTheme.cyanICE,
                            title: AMRLocalization.string("track.action.sonic_bridge", en: "Sonic Bridge from Track", ru: "Sonic Bridge от этого трека"),
                            subtitle: "\(track.artist) — \(track.name) → …"
                        ) {
                            launchBridge()
                        }

                        Divider().background(OLEDTheme.hairlineBorder)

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

                        Divider().background(OLEDTheme.hairlineBorder)

                        actionRow(
                            icon: "person.wave.2",
                            tint: OLEDTheme.emerald,
                            title: AMRLocalization.string("track.action.radio_artist", en: "Create Radio from Artist", ru: "Создать радио по исполнителю"),
                            subtitle: track.artist
                        ) {
                            HapticsManager.transportAction()
                            Task {
                                await session.createRadioFromArtist(track.artist)
                                dismiss()
                            }
                        }

                        if session.deviceAuth?.allowLibraryModification ?? true {
                            Divider().background(OLEDTheme.hairlineBorder)

                            actionRow(
                                icon: inLibrary ? "trash" : "plus.circle",
                                tint: inLibrary ? .red : OLEDTheme.primaryText,
                                title: inLibrary
                                    ? AMRLocalization.string("track.action.remove_lib", en: "Remove from Library", ru: "Удалить из медиатеки")
                                    : AMRLocalization.string("track.action.add_lib", en: "Add to Library", ru: "Добавить в медиатеку"),
                                subtitle: track.name
                            ) {
                                HapticsManager.tap()
                                if inLibrary {
                                    showDeleteConfirm = true
                                } else {
                                    Task {
                                        await session.addToLibrary(track)
                                        dismiss()
                                    }
                                }
                            }
                        }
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
                AMRLocalization.format("track.confirm_delete", en: "Remove “%@” from your Music Library?", ru: "Удалить «%@» из медиатеки Music?", track.name),
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button(AMRLocalization.string("track.action.remove_lib", en: "Remove from Library", ru: "Удалить из медиатеки"), role: .destructive) {
                    Task {
                        await session.removeFromLibrary(track)
                        dismiss()
                    }
                }
                Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
            }
            .sheet(isPresented: $showAlbumSheet) {
                if let resolvedAlbum {
                    NavigationStack {
                        AlbumDetailView(session: session, album: resolvedAlbum)
                    }
                }
            }
            .sheet(isPresented: $showArtistSheet) {
                NavigationStack {
                    ArtistDetailView(
                        session: session,
                        artist: ArtistInfo(name: track.artist, artwork: track.artworkUrl)
                    )
                }
            }
            .sheet(item: $presentedBooklet) { booklet in
                BookletSheetView(booklet: booklet, transport: session.currentTransport, session: session)
            }
            .task(id: "\(track.id)-\(track.album)-\(track.catalogId ?? "")") {
                availableBooklet = nil
                let cleanAlbum = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanAlbum.isEmpty else {
                    return
                }
                if let current = session.currentTrackBooklet,
                   current.isAvailable,
                   (track.id == session.playerStatus.track?.id ||
                    (cleanAlbum.caseInsensitiveCompare(session.playerStatus.track?.album ?? "") == .orderedSame &&
                     (track.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                      track.artist.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(session.playerStatus.track?.artist ?? "") == .orderedSame))) {
                    availableBooklet = current
                    return
                }
                let fetched = await session.cachedOrFetchBooklet(
                    albumId: track.catalogId,
                    album: cleanAlbum,
                    artist: track.artist,
                    trackName: track.name
                )
                guard !Task.isCancelled else { return }
                availableBooklet = (fetched?.isAvailable == true) ? fetched : nil
            }
        }
    }

    private var trackBannerCard: some View {
        HStack(spacing: 12) {
            ArtworkImageView(
                artworkPath: track.artworkUrl,
                transport: session.currentTransport,
                cornerRadius: 10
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
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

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
        isWorking = true
        Task {
            defer { isWorking = false }
            let stub = AlbumInfo(
                id: track.catalogId ?? "",
                name: track.album,
                artist: track.artist,
                artwork: track.artworkUrl
            )
            let fetched = (try? await session.fetchAlbumDetail(forTrack: track)) ?? stub
            if let onNavigateToAlbum {
                dismiss()
                onNavigateToAlbum(fetched)
            } else {
                resolvedAlbum = fetched
                showAlbumSheet = true
            }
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
                albumId: track.catalogId,
                album: track.album,
                artist: track.artist,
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
            openInlineBooklet(booklet)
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
        let seed = [track.artist, track.name].filter { !$0.isEmpty }.joined(separator: " — ")
        dismiss()
        onLaunchSonicBridge?(seed)
    }
}
