import AMRKit
import AppIntents
import SwiftUI
import UIKit

@MainActor
final class AMRAppDelegate: NSObject, UIApplicationDelegate {
    weak var remoteMediaController: AMRRemoteMediaController?
    weak var liveActivityController: AMRLiveActivityController?

    func applicationWillTerminate(_ application: UIApplication) {
        remoteMediaController?.tearDownOnTerminate()
        AMRLiveActivityController.terminateAllActivitiesSynchronouslyOnExit()
    }
}

@main
struct AMRClientApp: App {
    @UIApplicationDelegateAdaptor(AMRAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: AMRSessionStore
    @State private var liveActivityController: AMRLiveActivityController
    @State private var remoteMediaController: AMRRemoteMediaController

    init() {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let store = AMRSessionStore(
            deviceName: UIDevice.current.name,
            deviceType: isPad ? .tablet : .mobile
        )
        let liveController = AMRLiveActivityController()
        let remoteController = AMRRemoteMediaController()
        remoteController.bind(to: store)
        remoteController.onRemoteCommandCompleted = { activeStore in
            await liveController.syncImmediatelyAfterIntent(with: activeStore)
        }
        store.onSystemMediaSyncRequested = { activeStore in
            remoteController.sync(with: activeStore)
            liveController.enqueueSync(with: activeStore)
            AMRPhoneWatchBridge.shared.pushContextIfNeeded()
        }
        AMRPhoneWatchBridge.shared.bind(to: store)
        AMRPlaybackIntentDispatcher.shared.bind(to: store)
        AMRPlaybackIntentDispatcher.shared.onAfterCommandExecuted = { activeStore in
            remoteController.sync(with: activeStore, isSceneActive: UIApplication.shared.applicationState == .active)
            await liveController.syncImmediatelyAfterIntent(with: activeStore)
        }
        AMRAppShortcutsProvider.updateAppShortcutParameters()
        _session = State(initialValue: store)
        _liveActivityController = State(initialValue: liveController)
        _remoteMediaController = State(initialValue: remoteController)
    }

    var body: some Scene {
        WindowGroup {
            RootRouterView(session: session)
                .environment(\.locale, AMRLocalization.currentLocale)
                .preferredColorScheme(.dark)
                .tint(.primary)
                .task {
                    appDelegate.remoteMediaController = remoteMediaController
                    appDelegate.liveActivityController = liveActivityController
                    AMRPlaybackIntentDispatcher.shared.bind(to: session)
                    remoteMediaController.bind(to: session)
                    AMRPhoneWatchBridge.shared.bind(to: session)
                    session.onSystemMediaSyncRequested = { [remoteMediaController, liveActivityController] activeStore in
                        remoteMediaController.sync(with: activeStore)
                        liveActivityController.enqueueSync(with: activeStore)
                        AMRPhoneWatchBridge.shared.pushContextIfNeeded()
                    }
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
                .onOpenURL { url in
                    if url.scheme?.lowercased() == "amr", url.host?.lowercased() == "open" {
                        let target = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
                        session.pendingDeepLinkTarget = target
                        NotificationCenter.default.post(
                            name: Notification.Name("AMRDeepLinkOpenNotification"),
                            object: target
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
                    session.setSceneForeground(newPhase != .background)
                    remoteMediaController.sync(with: session, isSceneActive: newPhase == .active)
                    switch newPhase {
                    case .active:
                        Task {
                            await session.handleScenePhaseActive()
                            liveActivityController.enqueueSync(with: session)
                            remoteMediaController.sync(with: session, isSceneActive: true)
                            AMRPhoneWatchBridge.shared.pushContextIfNeeded()
                        }
                    case .background, .inactive:
                        break
                    @unknown default:
                        break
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
            if (!session.isInitialStartupComplete && session.activeHostProfile == nil && !session.isDemoMode)
                || (session.isColdLaunchHandshakeMaskActive && !session.canDisplayConnectedShell) {
                OLEDTheme.canvasBackground.ignoresSafeArea()
            } else if session.shouldShowWelcome {
                WelcomeConnectionView(session: session)
            } else if case .awaitingApproval(let profile, let auth) = session.connectionState {
                PendingAuthorizationView(session: session, profile: profile, auth: auth)
            } else if session.deviceAuth?.removed == true, case .failed = session.connectionState {
                ReconnectOverlayView(session: session, state: session.connectionState)
            } else if session.canDisplayConnectedShell {
                MainShellView(session: session)
            } else {
                switch session.connectionState {
                case .connected, .demo:
                    MainShellView(session: session)
                case .awaitingApproval(let profile, let auth):
                    PendingAuthorizationView(session: session, profile: profile, auth: auth)
                case .connecting, .authenticating, .reconnecting, .failed:
                    ReconnectOverlayView(session: session, state: session.connectionState)
                case .disconnected:
                    if session.activeHostProfile != nil {
                        ReconnectOverlayView(session: session, state: session.connectionState)
                    } else {
                        WelcomeConnectionView(session: session)
                    }
                }
            }
        }
    }
}
