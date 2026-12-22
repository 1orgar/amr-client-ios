import AMRKit
import SwiftUI
import WatchKit

@main
struct AMRWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: AMRSessionStore
    @State private var companionBridge: AMRWatchCompanionBridge

    init() {
        let watchName = WKInterfaceDevice.current().name.trimmingCharacters(in: .whitespacesAndNewlines)
        let store = AMRSessionStore(
            deviceName: watchName.isEmpty ? "Apple Watch" : watchName,
            deviceType: .mobile
        )
        let bridge = AMRWatchCompanionBridge()
        AMRPlaybackIntentDispatcher.shared.bind(to: store)
        _session = State(initialValue: store)
        _companionBridge = State(initialValue: bridge)
    }

    var body: some Scene {
        WindowGroup {
            WatchRootRouterView(session: session, companionBridge: companionBridge)
                .environment(\.locale, AMRLocalization.currentLocale)
                .task {
                    companionBridge.bind(to: session)
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--demo") {
                        await session.startDemoMode()
                        return
                    }
                    #endif
                    if !session.isInitialStartupComplete {
                        await session.bootstrapOnLaunch()
                    }
                    if session.activeHostProfile == nil && !session.isDemoMode {
                        await companionBridge.requestSyncFromPhone(autoConnect: true)
                    }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    session.setSceneForeground(newPhase != .background)
                    if newPhase == .active {
                        Task {
                            await session.handleScenePhaseActive()
                            if session.activeHostProfile == nil && !session.isDemoMode {
                                await companionBridge.requestSyncFromPhone(autoConnect: false)
                            }
                        }
                    }
                }
        }
    }
}

private struct WatchRootRouterView: View {
    @Bindable var session: AMRSessionStore
    @Bindable var companionBridge: AMRWatchCompanionBridge

    var body: some View {
        Group {
            if (!session.isInitialStartupComplete && session.activeHostProfile == nil && !session.isDemoMode)
                || (session.isColdLaunchHandshakeMaskActive && !session.canDisplayConnectedShell) {
                ZStack {
                    Color.black.ignoresSafeArea()
                    ProgressView()
                }
            } else if session.shouldShowWelcome {
                WatchWelcomeView(session: session, companionBridge: companionBridge)
            } else if case .awaitingApproval(let profile, let auth) = session.connectionState {
                WatchPendingApprovalView(session: session, companionBridge: companionBridge, profile: profile, auth: auth)
            } else if session.deviceAuth?.removed == true, case .failed = session.connectionState {
                WatchReconnectView(session: session, companionBridge: companionBridge, state: session.connectionState)
            } else if session.canDisplayConnectedShell {
                WatchMainPagerView(session: session, companionBridge: companionBridge)
            } else {
                switch session.connectionState {
                case .connected, .demo:
                    WatchMainPagerView(session: session, companionBridge: companionBridge)
                case .awaitingApproval(let profile, let auth):
                    WatchPendingApprovalView(session: session, companionBridge: companionBridge, profile: profile, auth: auth)
                case .connecting, .authenticating, .reconnecting, .failed:
                    WatchReconnectView(session: session, companionBridge: companionBridge, state: session.connectionState)
                case .disconnected:
                    if session.activeHostProfile != nil {
                        WatchReconnectView(session: session, companionBridge: companionBridge, state: session.connectionState)
                    } else {
                        WatchWelcomeView(session: session, companionBridge: companionBridge)
                    }
                }
            }
        }
    }
}

/// 4-page swipeable Apple Watch interface:
/// 0: Now Playing (Digital Crown volume + transport)
/// 1: Queue (Shuffle/Repeat + Up Next)
/// 2: Library (Stations + Playlists)
/// 3: Audio Control (Amp, DRC, Ducking, Signal Path, DSP presets, Server)
private struct WatchMainPagerView: View {
    @Bindable var session: AMRSessionStore
    @Bindable var companionBridge: AMRWatchCompanionBridge
    @State private var selectedTab: Int = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "--watch-tab"),
           idx + 1 < args.count,
           let parsed = Int(args[idx + 1]),
           (0...3).contains(parsed) {
            return parsed
        }
        #endif
        return 0
    }()

    var body: some View {
        TabView(selection: $selectedTab) {
            WatchNowPlayingView(session: session, isActiveTab: selectedTab == 0)
                .tag(0)

            WatchQueueView(session: session)
                .tag(1)

            WatchLibraryView(session: session, selectedTab: $selectedTab)
                .tag(2)

            WatchAudioControlView(session: session, companionBridge: companionBridge)
                .tag(3)
        }
        .tabViewStyle(.page)
    }
}
