import AMRKit
import AppIntents
import SwiftUI
import UIKit

struct AMRAppIntentsPackageRegistration: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] {
        [AMRKitAppIntentsPackage.self]
    }
}

@main
struct AMRClientApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: AMRSessionStore
    @State private var liveActivityController = AMRLiveActivityController()
    @State private var remoteMediaController = AMRRemoteMediaController()

    init() {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let store = AMRSessionStore(
            deviceName: UIDevice.current.name,
            deviceType: isPad ? .tablet : .mobile
        )
        AMRPlaybackIntentDispatcher.shared.bind(to: store)
        AMRAppShortcutsProvider.updateAppShortcutParameters()
        _session = State(initialValue: store)
    }

    private struct SystemSyncTrigger: Equatable {
        let connectionState: AMRConnectionState
        let preferLockScreen: Bool
        let preferHardwareVolume: Bool
        let serverAllowsLockScreen: Bool
        let trackId: String?
        let trackName: String?
        let artistName: String?
        let artworkUrl: String?
        let isFavorited: Bool
        let qualityPill: String
        let isPlaying: Bool
        let progressBucket: Int
        let durationBucket: Int
        let isVolumeAvailable: Bool
        let ambientTint: [Int]?
    }

    private var systemSyncTrigger: SystemSyncTrigger {
        let safePos = session.playerStatus.position.isFinite ? max(0, session.playerStatus.position) : 0
        let safeDur = session.playerStatus.duration.isFinite ? max(0, session.playerStatus.duration) : 0
        return SystemSyncTrigger(
            connectionState: session.connectionState,
            preferLockScreen: session.preferLockScreenControls,
            preferHardwareVolume: session.preferHardwareVolumeControls,
            serverAllowsLockScreen: session.deviceAuth?.lockScreenControls ?? true,
            trackId: session.playerStatus.track?.id,
            trackName: session.playerStatus.track?.name,
            artistName: session.playerStatus.track?.artist,
            artworkUrl: session.playerStatus.track?.artworkUrl,
            isFavorited: session.playerStatus.track?.favorited ?? false,
            qualityPill: session.playerStatus.shortQualityPill,
            isPlaying: session.playerStatus.isPlaying,
            progressBucket: Int((safePos / 15.0).rounded(.down)),
            durationBucket: Int(safeDur.rounded()),
            isVolumeAvailable: session.playerStatus.isVolumeControlAvailable,
            ambientTint: session.ambientRGB.first
        )
    }

    var body: some Scene {
        WindowGroup {
            RootRouterView(session: session)
                .id(session.uiLanguageRevision)
                .preferredColorScheme(.dark)
                .tint(.primary)
                .task {
                    AMRPlaybackIntentDispatcher.shared.bind(to: session)
                    remoteMediaController.bind(to: session)
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--landscape"),
                       let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                        windowScene.requestGeometryUpdate(
                            .iOS(interfaceOrientations: .landscapeRight),
                            errorHandler: Self.noopGeometryErrorHandler()
                        )
                    } else if ProcessInfo.processInfo.arguments.contains("--portrait"),
                              let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                        windowScene.requestGeometryUpdate(
                            .iOS(interfaceOrientations: .portrait),
                            errorHandler: Self.noopGeometryErrorHandler()
                        )
                    }
                    if ProcessInfo.processInfo.arguments.contains("--demo") {
                        await session.startDemoMode()
                        liveActivityController.enqueueSync(with: session)
                        remoteMediaController.sync(with: session, isSceneActive: scenePhase == .active)
                        return
                    }
                    if let connectIdx = ProcessInfo.processInfo.arguments.firstIndex(of: "--connect"),
                       connectIdx + 1 < ProcessInfo.processInfo.arguments.count {
                        let address = ProcessInfo.processInfo.arguments[connectIdx + 1]
                        await session.connectManual(address: address)
                        return
                    }
                    #endif
                    if !session.isInitialStartupComplete {
                        await session.bootstrapOnLaunch()
                    }
                    liveActivityController.enqueueSync(with: session)
                    remoteMediaController.sync(with: session, isSceneActive: scenePhase == .active)
                }
                .onChange(of: systemSyncTrigger) { _, _ in
                    remoteMediaController.sync(with: session, isSceneActive: scenePhase == .active)
                    liveActivityController.enqueueSync(with: session)
                }
                .onOpenURL { url in
                    if url.scheme?.lowercased() == "amr", url.host?.lowercased() == "open" {
                        NotificationCenter.default.post(
                            name: Notification.Name("AMRDeepLinkOpenNotification"),
                            object: url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
                        )
                        return
                    }
                    Task {
                        if let invite = try? QRInviteParser.parse(url.absoluteString) {
                            await session.connect(invite: invite)
                        }
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    remoteMediaController.sync(with: session, isSceneActive: newPhase == .active)
                    if newPhase == .active {
                        Task {
                            await session.handleScenePhaseActive()
                        }
                    }
                }
        }
    }

    nonisolated private static func noopGeometryErrorHandler() -> (any Error) -> Void {
        { _ in }
    }
}

private struct RootRouterView: View {
    @Bindable var session: AMRSessionStore

    var body: some View {
        Group {
            if session.shouldShowWelcome {
                WelcomeConnectionView(session: session)
            } else {
                switch session.connectionState {
                case .connected, .demo:
                    MainShellView(session: session)
                case .awaitingApproval(let profile, let auth):
                    PendingAuthorizationView(session: session, profile: profile, auth: auth)
                case .connecting, .authenticating, .reconnecting, .failed:
                    ReconnectOverlayView(session: session, state: session.connectionState)
                case .disconnected:
                    WelcomeConnectionView(session: session)
                }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.connectionState)
    }
}
