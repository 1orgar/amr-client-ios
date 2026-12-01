import AMRKit
import SwiftUI
import UIKit

@main
struct AMRClientApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: AMRSessionStore

    init() {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let store = AMRSessionStore(
            deviceName: UIDevice.current.name,
            deviceType: isPad ? .tablet : .mobile
        )
        _session = State(initialValue: store)
    }

    var body: some Scene {
        WindowGroup {
            RootRouterView(session: session)
                .preferredColorScheme(.dark)
                .tint(.primary)
                .task {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--landscape"),
                       let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                        windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
                    } else if ProcessInfo.processInfo.arguments.contains("--portrait"),
                              let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                        windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
                    }
                    if ProcessInfo.processInfo.arguments.contains("--demo") {
                        await session.startDemoMode()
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
                }
                .onOpenURL { url in
                    Task {
                        if let invite = try? QRInviteParser.parse(url.absoluteString) {
                            await session.connect(invite: invite)
                        }
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        Task {
                            await session.handleScenePhaseActive()
                        }
                    }
                }
        }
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
