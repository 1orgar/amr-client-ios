import AMRKit
import SwiftUI

/// Full-screen connection gate presented when an AMR Mac host is unreachable after the silent
/// reconnect grace window expires, during first-time host handshake, or when authorization is revoked.
public struct ReconnectOverlayView: View {
    @Bindable var session: AMRSessionStore
    public let state: AMRConnectionState

    public init(session: AMRSessionStore, state: AMRConnectionState) {
        self.session = session
        self.state = state
    }

    private var targetProfile: HostProfile? {
        switch state {
        case .connecting(let p), .authenticating(let p), .reconnecting(let p, _, _), .connected(let p), .awaitingApproval(let p, _):
            return p
        case .failed(let p, _):
            return p ?? session.activeHostProfile
        case .disconnected, .demo:
            return session.activeHostProfile
        }
    }

    private var isActivelyConnecting: Bool {
        if session.deviceAuth?.removed == true { return false }
        return session.isInitialConnectPending || session.isManualReconnectPending
    }

    public var body: some View {
        ZStack {
            AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.07)

            VStack(spacing: 20) {
                if isActivelyConnecting {
                    ProgressView()
                        .controlSize(.large)
                        .tint(OLEDTheme.brandPink)
                } else {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(OLEDTheme.amberWarn)
                }

                VStack(spacing: 8) {
                    Text(titleText)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(OLEDTheme.primaryText)
                        .multilineTextAlignment(.center)

                    Text(subtitleText)
                        .font(.subheadline)
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 12) {
                    Button {
                        HapticsManager.tap()
                        Task { await session.reconnectNow() }
                    } label: {
                        Text(AMRLocalization.string("reconnect.retry_now", en: "Retry Now", ru: "Повторить"))
                            .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(OLEDTheme.brandPink)
                    .disabled(isActivelyConnecting)

                    Button {
                        HapticsManager.tap()
                        Task { await session.disconnectAndReturnToWelcome() }
                    } label: {
                        Text(AMRLocalization.string("auth.switch_mac.short", en: "Switch Mac", ru: "Другой Mac"))
                            .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(26)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(24)
        }
    }

    private var titleText: String {
        if isActivelyConnecting {
            if case .authenticating(let profile) = state {
                return AMRLocalization.format(
                    "conn.authenticating",
                    en: "Registering with %@…",
                    ru: "Авторизация на %@…",
                    profile.displayName
                )
            }
            let hostLabel = targetProfile?.displayName ?? "Mac"
            return AMRLocalization.format(
                "conn.connecting",
                en: "Connecting to %@…",
                ru: "Подключение к %@…",
                hostLabel
            )
        }
        return AMRLocalization.string("conn.failed", en: "Connection Unavailable", ru: "Нет связи с сервером")
    }

    private var subtitleText: String {
        if isActivelyConnecting {
            return AMRLocalization.string(
                "conn.wait_hint",
                en: "Establishing a low-latency session over LAN.",
                ru: "Установка соединения по локальной сети."
            )
        }
        if case .failed(let profile, let message) = state,
           !message.isEmpty,
           (session.deviceAuth?.removed == true || !session.hasEstablishedSessionForActiveHost) {
            let hostLabel = (profile ?? targetProfile)?.displayName ?? "Mac"
            return "\(hostLabel): \(message)"
        }
        if let profile = targetProfile {
            return AMRLocalization.format(
                "conn.unreachable_hint",
                en: "%@ (%@:%d) is unreachable. Make sure AMR Server is running on your Mac on the same Wi‑Fi network.",
                ru: "Сервер %@ (%@:%d) недоступен. Убедитесь, что AMR запущен на Mac в одной сети Wi‑Fi.",
                profile.displayName,
                profile.effectiveHost,
                profile.port
            )
        }
        return AMRLocalization.string(
            "conn.unreachable_generic",
            en: "Make sure AMR Server is running on your Mac on the same Wi‑Fi network.",
            ru: "Убедитесь, что AMR запущен на Mac в одной сети Wi‑Fi."
        )
    }
}
