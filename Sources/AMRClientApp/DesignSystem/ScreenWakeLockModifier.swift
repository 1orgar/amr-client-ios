import SwiftUI
import UIKit

@MainActor
private enum ScreenWakeLockCoordinator {
    private static var activeTokens: Set<UUID> = []

    static func setHeld(_ held: Bool, for token: UUID) {
        if held {
            activeTokens.insert(token)
        } else {
            activeTokens.remove(token)
        }
        UIApplication.shared.isIdleTimerDisabled = !activeTokens.isEmpty
    }
}

/// Prevents iPhone/iPad screen dimming and auto-lock while StandBy / TV Mode
/// (or Mobile Landscape StandBy) is visible and playback is active.
public struct KeepScreenAwakeModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var token = UUID()
    public let isEnabled: Bool

    public func body(content: Content) -> some View {
        content
            .onAppear { sync() }
            .onDisappear {
                ScreenWakeLockCoordinator.setHeld(false, for: token)
            }
            .onChange(of: isEnabled) { _, _ in sync() }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    sync()
                } else {
                    ScreenWakeLockCoordinator.setHeld(false, for: token)
                }
            }
    }

    private func sync() {
        let active = (scenePhase == .active) && isEnabled
        ScreenWakeLockCoordinator.setHeld(active, for: token)
    }
}

public extension View {
    func amrKeepScreenAwake(when condition: Bool) -> some View {
        modifier(KeepScreenAwakeModifier(isEnabled: condition))
    }
}
