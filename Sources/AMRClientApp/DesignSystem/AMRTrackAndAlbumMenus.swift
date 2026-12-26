import AMRKit
import SwiftUI

public extension View {
    /// Native long-press `.contextMenu` for track cards & track rows across Home, Library, Albums, Artists, Queue, and Search.
    func amrTrackContextMenu(
        track: TrackInfo,
        session: AMRSessionStore,
        onPlayNow: (() -> Void)? = nil,
        onGoToAlbum: (() -> Void)? = nil,
        onGoToArtist: (() -> Void)? = nil,
        onLaunchSonicBridge: ((String) -> Void)? = nil,
        onRemoveFromQueue: (() -> Void)? = nil,
        onMoreActions: (() -> Void)? = nil
    ) -> some View {
        let canModifyLibrary = session.deviceAuth?.allowLibraryModification ?? true
        let inLibrary = session.isTrackInLibrary(track)
        let trimmedArtist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerArtist = trimmedArtist.lowercased()
        let hasValidArtist = !trimmedArtist.isEmpty
            && trimmedArtist != "—"
            && lowerArtist != "various artists"
            && lowerArtist != "apple music"
            && lowerArtist != "разные артисты"
            && lowerArtist != "разные исполнители"
        let hasValidAlbum = !track.album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return self.contextMenu {
            if let onPlayNow {
                Button {
                    HapticsManager.transportAction()
                    onPlayNow()
                } label: {
                    Label(AMRLocalization.string("common.play", en: "Play", ru: "Слушать"), systemImage: "play.fill")
                }
            }

            Button {
                HapticsManager.transportAction()
                Task { await session.playNextInQueue(track) }
            } label: {
                Label(AMRLocalization.string("track.action.play_next", en: "Play Next", ru: "Включить далее"), systemImage: "text.line.first.and.arrowtriangle.forward")
            }

            Button {
                HapticsManager.tap()
                Task { await session.addTrackToQueue(track) }
            } label: {
                Label(AMRLocalization.string("track.action.add_queue", en: "Add to Queue", ru: "Добавить в очередь"), systemImage: "text.append")
            }

            if let onRemoveFromQueue {
                Button(role: .destructive) {
                    HapticsManager.tap()
                    onRemoveFromQueue()
                } label: {
                    Label(AMRLocalization.string("queue.remove", en: "Remove from Queue", ru: "Удалить из очереди"), systemImage: "trash")
                }
            }

            Divider()

            if hasValidAlbum, let onGoToAlbum {
                Button {
                    HapticsManager.tap()
                    onGoToAlbum()
                } label: {
                    Label(AMRLocalization.string("track.action.go_album", en: "Go to Album", ru: "Перейти к альбому"), systemImage: "square.stack")
                }
            }

            if hasValidArtist, let onGoToArtist {
                Button {
                    HapticsManager.tap()
                    onGoToArtist()
                } label: {
                    Label(AMRLocalization.string("track.action.go_artist", en: "Go to Artist", ru: "Перейти к артисту"), systemImage: "music.mic")
                }
            }

            if hasValidArtist {
                Button {
                    HapticsManager.transportAction()
                    Task { await session.createRadioFromArtist(trimmedArtist) }
                } label: {
                    Label(AMRLocalization.string("artist.radio", en: "Artist Radio", ru: "Радио по артисту"), systemImage: "dot.radiowaves.left.and.right")
                }
            }

            if session.isAICuratorEnabled, let onLaunchSonicBridge {
                Button {
                    HapticsManager.tap()
                    onLaunchSonicBridge("\(track.artist) — \(track.name)")
                } label: {
                    Label(AMRLocalization.string("track.action.sonic_bridge", en: "Sonic Bridge from Track", ru: "Sonic Bridge от этого трека"), systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                }
            }

            if canModifyLibrary && !track.name.isEmpty {
                Divider()
                Button(role: inLibrary ? .destructive : nil) {
                    HapticsManager.tap()
                    Task {
                        if inLibrary {
                            await session.removeFromLibrary(track)
                        } else {
                            await session.addToLibrary(track)
                        }
                    }
                } label: {
                    Label(
                        inLibrary
                            ? AMRLocalization.string("track.action.remove_lib", en: "Remove from Library", ru: "Удалить из медиатеки")
                            : AMRLocalization.string("track.action.add_lib", en: "Add to Library", ru: "Добавить в медиатеку"),
                        systemImage: inLibrary ? "trash" : "plus.circle"
                    )
                }
            }

            if let onMoreActions {
                Divider()
                Button {
                    HapticsManager.tap()
                    onMoreActions()
                } label: {
                    Label(AMRLocalization.string("track.actions.more", en: "More Options…", ru: "Ещё действия…"), systemImage: "ellipsis.circle")
                }
            }
        }
    }

    /// Native long-press `.contextMenu` for album cards across Home, Library, Artist Detail, and Search.
    func amrAlbumContextMenu(
        album: AlbumInfo,
        session: AMRSessionStore,
        onOpenAlbum: (() -> Void)? = nil,
        onOpenArtist: ((ArtistInfo) -> Void)? = nil
    ) -> some View {
        let canModifyLibrary = session.deviceAuth?.allowLibraryModification ?? true
        let inLibrary = session.isAlbumInLibrary(album)
        let trimmedArtist = album.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerArtist = trimmedArtist.lowercased()
        let hasValidArtist = !trimmedArtist.isEmpty
            && trimmedArtist != "—"
            && lowerArtist != "various artists"
            && lowerArtist != "apple music"
            && lowerArtist != "разные артисты"
            && lowerArtist != "разные исполнители"

        return self.contextMenu {
            Button {
                HapticsManager.transportAction()
                Task { await session.playAlbum(album, shuffle: false) }
            } label: {
                Label(AMRLocalization.string("common.play", en: "Play", ru: "Слушать"), systemImage: "play.fill")
            }

            Button {
                HapticsManager.transportAction()
                Task { await session.playAlbum(album, shuffle: true) }
            } label: {
                Label(AMRLocalization.string("common.shuffle", en: "Shuffle", ru: "Перемешать"), systemImage: "shuffle")
            }

            Button {
                HapticsManager.transportAction()
                Task { await session.enqueueAlbumNext(album) }
            } label: {
                Label(AMRLocalization.string("track.action.play_next", en: "Play Next", ru: "Включить далее"), systemImage: "text.line.first.and.arrowtriangle.forward")
            }

            Button {
                HapticsManager.tap()
                Task { await session.enqueueAlbumLast(album) }
            } label: {
                Label(AMRLocalization.string("track.action.add_queue", en: "Add to Queue", ru: "Добавить в очередь"), systemImage: "text.append")
            }

            Divider()

            if let onOpenAlbum {
                Button {
                    HapticsManager.tap()
                    onOpenAlbum()
                } label: {
                    Label(AMRLocalization.string("track.action.go_album", en: "Open Album", ru: "Открыть альбом"), systemImage: "square.stack")
                }
            }

            if hasValidArtist, let onOpenArtist {
                Button {
                    HapticsManager.tap()
                    onOpenArtist(ArtistInfo(name: trimmedArtist, artwork: album.artwork))
                } label: {
                    Label(AMRLocalization.string("track.action.go_artist", en: "Go to Artist", ru: "Перейти к артисту"), systemImage: "music.mic")
                }
            }

            if hasValidArtist {
                Button {
                    HapticsManager.transportAction()
                    Task { await session.createRadioFromArtist(trimmedArtist) }
                } label: {
                    Label(AMRLocalization.string("artist.radio", en: "Artist Radio", ru: "Радио по артисту"), systemImage: "dot.radiowaves.left.and.right")
                }
            }

            if canModifyLibrary && !album.name.isEmpty {
                Divider()
                Button(role: inLibrary ? .destructive : nil) {
                    HapticsManager.tap()
                    Task {
                        if inLibrary {
                            await session.removeAlbumFromLibrary(album)
                        } else {
                            await session.addAlbumToLibrary(album)
                        }
                    }
                } label: {
                    Label(
                        inLibrary
                            ? AMRLocalization.string("album.remove_library", en: "Remove from Library", ru: "Удалить из медиатеки")
                            : AMRLocalization.string("album.add_library", en: "Add to Library", ru: "Добавить в медиатеку"),
                        systemImage: inLibrary ? "trash" : "plus.circle"
                    )
                }
            }
        }
    }
}
