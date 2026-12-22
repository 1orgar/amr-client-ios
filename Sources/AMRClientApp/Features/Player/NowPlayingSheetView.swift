import AMRKit
import SwiftUI
import UIKit

/// Apple Music-style expandable Now Playing sheet presented from the floating Mini-Player bar
/// (or automatically upon starting playback). Seamlessly morphs into Compact Landscape StandBy
/// when an iPhone is rotated sideways while the player sheet is open.
public struct NowPlayingSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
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

    @State private var hasPresentedChildModal = false

    private var isIPadDevice: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    public var body: some View {
        GeometryReader { geo in
            let isCompactMobileLandscape = !isIPadDevice
                && (verticalSizeClass == .compact || (geo.size.width > geo.size.height && geo.size.height <= 540))
            let showLandscapeStandby = isCompactMobileLandscape && !hasPresentedChildModal

            ZStack {
                NowPlayingPaneView(
                    session: session,
                    isModalSheet: true,
                    isMotionSuppressed: showLandscapeStandby,
                    onDismiss: { dismiss() },
                    onOpenTVMode: onOpenTVMode.map { callback in
                        {
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(300))
                                callback()
                            }
                        }
                    },
                    onNavigateToAlbum: onNavigateToAlbum.map { callback in
                        { album in
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(300))
                                callback(album)
                            }
                        }
                    },
                    onLaunchSonicBridge: onLaunchSonicBridge.map { callback in
                        { query in
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(300))
                                callback(query)
                            }
                        }
                    },
                    onModalPresentationChange: { isPresenting in
                        hasPresentedChildModal = isPresenting
                    }
                )
                .opacity(showLandscapeStandby ? 0 : 1)
                .allowsHitTesting(!showLandscapeStandby)
                .accessibilityHidden(showLandscapeStandby)

                if showLandscapeStandby {
                    TVModeView(
                        session: session,
                        isCompactMobileLandscape: true,
                        onClose: nil,
                        onExpandToFullTV: nil
                    )
                    .transition(.opacity)
                    .zIndex(2)
                }
            }
        }
        .amrModalToastOverlay(session: session)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(32)
        .presentationBackground(OLEDTheme.pureBlack)
    }
}
