import AMRKit
import Foundation
import WatchConnectivity

/// Bridges `AMRClientApp` (iPhone) with `AMRWatchApp` (Apple Watch) via `WatchConnectivity`.
/// Syncs the active AMR server profile, saved servers, Demo Mode state, and on-demand single-use
/// LAN invite tokens so Apple Watch connects seamlessly without typing IP addresses.
@MainActor
final class AMRPhoneWatchBridge: NSObject {
    static let shared = AMRPhoneWatchBridge()

    private weak var sessionStore: AMRSessionStore?
    private var lastContextFingerprint: String = ""
    private var isActivated = false

    private override init() {
        super.init()
    }

    func bind(to store: AMRSessionStore) {
        self.sessionStore = store
        activateIfSupported()
        pushContextIfNeeded()
    }

    private func activateIfSupported() {
        guard WCSession.isSupported() else { return }
        let wc = WCSession.default
        if wc.delegate !== self {
            wc.delegate = self
        }
        if !isActivated || wc.activationState != .activated {
            isActivated = true
            wc.activate()
        }
    }

    /// Pushes the active host & saved host profiles to Apple Watch via `applicationContext`.
    func pushContextIfNeeded(force: Bool = false) {
        guard WCSession.isSupported() else { return }
        let wc = WCSession.default
        guard wc.activationState == .activated, wc.isPaired, wc.isWatchAppInstalled else { return }
        guard let store = sessionStore else { return }

        let activeHost = store.isDemoMode ? nil : store.activeHostProfile
        let savedHosts = store.savedProfiles
        let isDemo = store.isDemoMode

        let savedFingerprint = savedHosts
            .map { "\($0.id)|\($0.effectiveHost):\($0.port)|\($0.isTLS)|\($0.displayName)" }
            .joined(separator: ",")
        let fingerprint = "\(isDemo)|\(activeHost?.id ?? "")|\(activeHost?.effectiveHost ?? ""):\(activeHost?.port ?? 0)|\(activeHost?.isTLS ?? false)|\(activeHost?.displayName ?? "")|\(savedFingerprint)"
        guard force || fingerprint != lastContextFingerprint else { return }

        let payload = AMRWatchSyncPayload(
            activeHost: activeHost,
            savedHosts: savedHosts,
            isDemoMode: isDemo,
            inviteToken: nil
        )
        let dict = payload.toWatchConnectivityDictionary()
        guard !dict.isEmpty else { return }
        do {
            try wc.updateApplicationContext(dict)
            lastContextFingerprint = fingerprint
        } catch {
            // Keep previous fingerprint so the next trigger retries sending the context.
        }
    }

    private func buildInteractiveSyncReply() async -> [String: Any] {
        guard let store = sessionStore else {
            let storeFallback = HostProfileStore()
            let saved = await storeFallback.loadProfiles()
            let lastId = await storeFallback.lastActiveHostId()
            let active = saved.first(where: { $0.id == lastId }) ?? saved.first
            return AMRWatchSyncPayload(activeHost: active, savedHosts: saved, isDemoMode: false).toWatchConnectivityDictionary()
        }
        if store.isDemoMode {
            return AMRWatchSyncPayload(
                activeHost: nil,
                savedHosts: store.savedProfiles,
                isDemoMode: true
            ).toWatchConnectivityDictionary()
        }
        var activeHost = store.activeHostProfile
        var savedHosts = store.savedProfiles
        if activeHost == nil && savedHosts.isEmpty {
            let storeFallback = HostProfileStore()
            savedHosts = await storeFallback.loadProfiles()
            let lastId = await storeFallback.lastActiveHostId()
            activeHost = savedHosts.first(where: { $0.id == lastId }) ?? savedHosts.first
        }
        var inviteToken: String?
        if activeHost != nil, case .connected = store.connectionState {
            if let qr = try? await store.requestShareAccessQR(),
               let trimmed = qr.inviteToken?.trimmingCharacters(in: .whitespacesAndNewlines),
               !trimmed.isEmpty {
                inviteToken = trimmed
            }
        }
        return AMRWatchSyncPayload(
            activeHost: activeHost,
            savedHosts: savedHosts,
            isDemoMode: false,
            inviteToken: inviteToken
        ).toWatchConnectivityDictionary()
    }
}

extension AMRPhoneWatchBridge: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        guard activationState == .activated else { return }
        Task { @MainActor in
            self.pushContextIfNeeded(force: true)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.pushContextIfNeeded(force: true)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let cmd = message[AMRWatchSyncPayload.requestSyncCommandKey] as? String
        guard cmd == AMRWatchSyncPayload.requestSyncCommandValue else {
            replyHandler([:])
            return
        }
        // Bridge callback safely across Swift 6 concurrency boundary
        final class ReplyBox: @unchecked Sendable {
            let reply: ([String: Any]) -> Void
            init(_ reply: @escaping ([String: Any]) -> Void) { self.reply = reply }
        }
        let box = ReplyBox(replyHandler)
        Task { @MainActor in
            let response = await self.buildInteractiveSyncReply()
            box.reply(response)
        }
    }
}
