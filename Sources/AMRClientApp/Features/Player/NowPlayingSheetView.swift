import AMRKit
import SwiftUI

/// Fullscreen sheet wrapper around `NowPlayingPaneView` when opened from the iPhone Mini-Player
/// or Home Hero card.
public struct NowPlayingSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: AMRSessionStore
    public var onOpenTVMode: (() -> Void)?
    public var onNavigateToAlbum: ((AlbumInfo) -> Void)?
    public var onLaunchSonicBridge: ((String) -> Void)?

    public init(
        session: AMRSessionStore,
        onOpenTVMode: (() -> Void)? = nil,
        onNavigateToAlbum: ((AlbumInfo) -> Void)? = nil,
        onLaunchSonicBridge: ((String) -> Void)? = nil
    ) {
        self.session = session
        self.onOpenTVMode = onOpenTVMode
        self.onNavigateToAlbum = onNavigateToAlbum
        self.onLaunchSonicBridge = onLaunchSonicBridge
    }

    public var body: some View {
        NowPlayingPaneView(
            session: session,
            isModalSheet: true,
            onDismiss: { dismiss() },
            onOpenTVMode: onOpenTVMode.map { callback in
                {
                    dismiss()
                    callback()
                }
            },
            onNavigateToAlbum: onNavigateToAlbum.map { callback in
                { album in
                    dismiss()
                    callback(album)
                }
            },
            onLaunchSonicBridge: onLaunchSonicBridge.map { callback in
                { query in
                    dismiss()
                    callback(query)
                }
            }
        )
    }
}
