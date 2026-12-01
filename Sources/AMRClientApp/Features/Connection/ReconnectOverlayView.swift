import AMRKit
import SwiftUI

/// Non-blocking status surface when reconnecting to a known Mac or when a connection attempt fails.
public struct ReconnectOverlayView: View {
    @Bindable var session: AMRSessionStore
    public let state: AMRConnectionState

    public init(session: AMRSessionStore, state: AMRConnectionState) {
        self.session = session
        self.state = state
    }

    public var body: some View {
        ZStack {
            AmbientBackdropView(ambientRGB: session.ambientRGB, style: .minimalHeader, intensity: 0.07)

            VStack(spacing: 20) {
                if case .failed = state {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(.orange)
                } else {
                    ProgressView()
                        .controlSize(.large)
                        .tint(OLEDTheme.brandPink)
                }

                VStack(spacing: 8) {
                    Text(titleText)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(OLEDTheme.primaryText)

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
        switch state {
        case .connecting(let profile):
            return AMRLocalization.format("conn.connecting", en: "Connecting to %@…", ru: "Подключение к %@…", profile.displayName)
        case .authenticating(let profile):
            return AMRLocalization.format("conn.authenticating", en: "Registering with %@…", ru: "Авторизация на %@…", profile.displayName)
        case .reconnecting(let profile, let attempt, _):
            return AMRLocalization.format("conn.reconnecting", en: "Reconnecting to %@ (#%d)…", ru: "Переподключение к %@ (#%d)…", profile.displayName, attempt)
        case .failed:
            return AMRLocalization.string("conn.failed", en: "Connection Unavailable", ru: "Нет связи с сервером")
        default:
            return ""
        }
    }

    private var subtitleText: String {
        switch state {
        case .failed(let profile, let message):
            let hostLabel = profile?.displayName ?? "Mac"
            return "\(hostLabel): \(message)"
        case .reconnecting(let profile, _, _):
            return AMRLocalization.format(
                "conn.reconnecting_hint",
                en: "Waiting for %@:%d on the local network.",
                ru: "Ожидание ответа от %@:%d в локальной сети.",
                profile.effectiveHost,
                profile.port
            )
        default:
            return AMRLocalization.string(
                "conn.wait_hint",
                en: "Establishing a low-latency session over LAN.",
                ru: "Установка соединения по локальной сети."
            )
        }
    }
}
