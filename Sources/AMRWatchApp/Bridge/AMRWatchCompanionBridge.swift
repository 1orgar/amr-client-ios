import AMRKit
import Foundation
import Observation
import WatchConnectivity

/// Apple Watch side of `WatchConnectivity` for Zero-Touch Pairing with `AMRClientApp` on iPhone.
/// Receives synced server profiles (and ephemeral single-use LAN invite tokens on request)
/// and connects `AMRSessionStore` directly to AMRMac over Wi-Fi.
@MainActor
@Observable
final class AMRWatchCompanionBridge: NSObject {
    var isPhoneReachable: Bool = false
    var isSyncingWithPhone: Bool = false
    var lastSyncPayload: AMRWatchSyncPayload?
    var lastSyncError: String?

    private weak var sessionStore: AMRSessionStore?
    private var isActivated = false
    private var hasAppliedInitialPayload = false
    private var suppressAutoConnectUntilUserAction = false
    private var enteredDemoFromPhone = false

    override init() {
        super.init()
    }

    func bind(to store: AMRSessionStore) {
        self.sessionStore = store
        activateIfSupported()
    }

    func markUserDisconnected() {
        suppressAutoConnectUntilUserAction = true
        enteredDemoFromPhone = false
        lastSyncError = nil
    }

    func clearUserDisconnectSuppression() {
        suppressAutoConnectUntilUserAction = false
        lastSyncError = nil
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
        } else {
            isPhoneReachable = wc.isReachable
            let cachedContext = wc.receivedApplicationContext
            Task { @MainActor in
                if wc.isReachable {
                    await self.requestSyncFromPhone(autoConnect: false)
                } else {
                    _ = await self.consumeApplicationContext(cachedContext, forceAutoConnect: false)
                }
            }
        }
    }

    /// Requests the latest active server profile (plus a fresh single-use LAN invite token if connected)
    /// from the paired iPhone.
    func requestSyncFromPhone(autoConnect: Bool) async {
        if autoConnect {
            suppressAutoConnectUntilUserAction = false
        }
        guard WCSession.isSupported() else {
            if autoConnect {
                lastSyncError = AMRLocalization.string(
                    "watch.sync.unsupported",
                    en: "iPhone sync is unavailable on this watch.",
                    ru: "Синхронизация с iPhone недоступна на этих часах."
                )
            }
            return
        }
        let wc = WCSession.default
        guard wc.activationState == .activated else {
            if autoConnect {
                lastSyncError = AMRLocalization.string(
                    "watch.sync.activating",
                    en: "Waiting for iPhone connection…",
                    ru: "Ожидание связи с iPhone…"
                )
            }
            return
        }
        isPhoneReachable = wc.isReachable
        lastSyncError = nil

        if !wc.isReachable {
            let applied = await consumeApplicationContext(wc.receivedApplicationContext, forceAutoConnect: autoConnect)
            if !applied && autoConnect {
                lastSyncError = AMRLocalization.string(
                    "watch.sync.iphone_unreachable",
                    en: "iPhone is unreachable. Open AMR on iPhone or choose a server below.",
                    ru: "iPhone недоступен. Откройте AMR на iPhone или выберите сервер ниже."
                )
            }
            return
        }

        isSyncingWithPhone = true
        defer { isSyncingWithPhone = false }

        let payload: AMRWatchSyncPayload? = await Self.requestSyncPayloadFromPhone()

        if let payload {
            let didConnect = await applyPayload(payload, forceAutoConnect: autoConnect)
            if !didConnect && autoConnect && !payload.isDemoMode && payload.activeHost == nil {
                lastSyncError = AMRLocalization.string(
                    "watch.sync.no_server_on_iphone",
                    en: "No active AMR server on iPhone yet. Connect on iPhone or pick a Mac below.",
                    ru: "На iPhone нет активного сервера AMR. Подключитесь на iPhone или выберите Mac ниже."
                )
            }
        } else {
            let applied = await consumeApplicationContext(wc.receivedApplicationContext, forceAutoConnect: autoConnect)
            if !applied && autoConnect {
                lastSyncError = AMRLocalization.string(
                    "watch.sync.failed",
                    en: "Could not sync with iPhone. Open AMR on iPhone and try again.",
                    ru: "Не удалось получить данные с iPhone. Откройте AMR на iPhone и повторите."
                )
            }
        }
    }

    /// Runs `WCSession.sendMessage` in a `nonisolated` context so Swift 6 does not
    /// synthesize `@MainActor` runtime isolation checks (`_swift_task_checkIsolatedSwift`)
    /// on WatchConnectivity's background-queue `replyHandler` / `errorHandler` closures.
    nonisolated private static func requestSyncPayloadFromPhone() async -> AMRWatchSyncPayload? {
        await withCheckedContinuation { cont in
            final class ResumeOnce: @unchecked Sendable {
                private let lock = NSLock()
                private var done = false
                func take() -> Bool {
                    lock.lock()
                    defer { lock.unlock() }
                    if done { return false }
                    done = true
                    return true
                }
            }
            let once = ResumeOnce()
            let session = WCSession.default
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 6) {
                guard once.take() else { return }
                cont.resume(returning: nil)
            }
            session.sendMessage(
                [AMRWatchSyncPayload.requestSyncCommandKey: AMRWatchSyncPayload.requestSyncCommandValue],
                replyHandler: { dict in
                    guard once.take() else { return }
                    let decoded = AMRWatchSyncPayload.fromWatchConnectivityDictionary(dict)
                    cont.resume(returning: decoded)
                },
                errorHandler: { _ in
                    guard once.take() else { return }
                    cont.resume(returning: nil)
                }
            )
        }
    }

    @discardableResult
    private func consumeApplicationContext(_ context: [String: Any], forceAutoConnect: Bool = false) async -> Bool {
        guard let payload = AMRWatchSyncPayload.fromWatchConnectivityDictionary(context) else { return false }
        return await applyPayload(payload, forceAutoConnect: forceAutoConnect)
    }

    @discardableResult
    private func applyPayload(_ payload: AMRWatchSyncPayload, forceAutoConnect: Bool) async -> Bool {
        self.lastSyncPayload = payload
        guard let store = sessionStore else { return false }

        if payload.isDemoMode {
            if forceAutoConnect || (!suppressAutoConnectUntilUserAction && store.activeHostProfile == nil && !store.isDemoMode) {
                hasAppliedInitialPayload = true
                enteredDemoFromPhone = true
                lastSyncError = nil
                await store.startDemoMode()
                return true
            }
            return store.isDemoMode
        }

        guard let phoneHost = payload.activeHost else { return false }

        let shouldAutoConnect: Bool = {
            if forceAutoConnect { return true }
            if case .awaitingApproval = store.connectionState,
               let tok = payload.inviteToken, !tok.isEmpty {
                return true
            }
            if suppressAutoConnectUntilUserAction { return false }
            if store.isDemoMode {
                return enteredDemoFromPhone
            }
            if store.activeHostProfile == nil {
                return true
            }
            if store.activeHostProfile?.id != phoneHost.id {
                return true
            }
            return false
        }()

        guard shouldAutoConnect else { return false }
        hasAppliedInitialPayload = true
        enteredDemoFromPhone = false
        suppressAutoConnectUntilUserAction = false
        lastSyncError = nil

        let invite = payload.inviteToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        await store.connect(to: phoneHost, inviteToken: (invite?.isEmpty == false) ? invite : nil)
        return true
    }
}

extension AMRWatchCompanionBridge: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: (any Error)?
    ) {
        guard activationState == .activated else { return }
        let reachable = session.isReachable
        let cachedPayload = AMRWatchSyncPayload.fromWatchConnectivityDictionary(session.receivedApplicationContext)
        Task { @MainActor in
            self.isPhoneReachable = reachable
            if reachable {
                await self.requestSyncFromPhone(autoConnect: false)
                if self.lastSyncPayload == nil, let cachedPayload {
                    _ = await self.applyPayload(cachedPayload, forceAutoConnect: false)
                }
            } else if let cachedPayload {
                _ = await self.applyPayload(cachedPayload, forceAutoConnect: false)
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
            guard reachable, let store = self.sessionStore else { return }
            let needsApprovalToken: Bool = {
                if case .awaitingApproval = store.connectionState { return true }
                return false
            }()
            let needsInitialHost = (store.activeHostProfile == nil && !store.isDemoMode && !self.suppressAutoConnectUntilUserAction)
            if needsApprovalToken || needsInitialHost {
                await self.requestSyncFromPhone(autoConnect: false)
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let payload = AMRWatchSyncPayload.fromWatchConnectivityDictionary(applicationContext)
        Task { @MainActor in
            if let payload {
                _ = await self.applyPayload(payload, forceAutoConnect: false)
            }
        }
    }
}
