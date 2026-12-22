import AMRKit
import SwiftUI
import WatchKit

/// Connection hub on Apple Watch supporting:
/// 1) Zero-Touch Pairing via paired iPhone (`WatchConnectivity`)
/// 2) Direct Bonjour (`_amr._tcp`) discovery on local Wi-Fi
/// 3) Saved servers & manual IP entry
/// 4) Built-in Demo Mode
struct WatchWelcomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var session: AMRSessionStore
    @Bindable var companionBridge: AMRWatchCompanionBridge

    @State private var manualAddress: String = ""
    @State private var showManualEntry: Bool = false

    private var discovery: BonjourDiscoveryService {
        session.bonjourService
    }

    var body: some View {
        NavigationStack {
            List {
                // Header
                Section {
                    HStack(spacing: 8) {
                        Image("AMRBrandIcon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("AMR")
                                .font(.system(size: 15, weight: .bold))
                            Text(AMRLocalization.string("watch.welcome.subtitle", en: "Hi-Res Mac Remote", ru: "Пульт для AMR Mac"))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(Color.clear)
                }

                // Inline error feedback (iPhone sync or manual connect error)
                if let errorText = companionBridge.lastSyncError ?? session.bannerError, !errorText.isEmpty {
                    Section {
                        Text(errorText)
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                }

                // Sync from iPhone (Zero-Touch Pairing)
                Section {
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        Task { await companionBridge.requestSyncFromPhone(autoConnect: true) }
                    } label: {
                        HStack(spacing: 8) {
                            if companionBridge.isSyncingWithPhone {
                                ProgressView()
                                    .frame(width: 18, height: 18)
                            } else {
                                Image(systemName: "iphone.radiowaves.left.and.right")
                                    .foregroundStyle(Color.accentColor)
                            }
                            Text(AMRLocalization.string("watch.welcome.sync_iphone", en: "Connect via iPhone", ru: "Взять с iPhone"))
                                .font(.system(size: 13, weight: .semibold))
                        }
                    }
                }

                // Saved Mac profiles (from Watch or synced from iPhone)
                let savedList = mergedSavedHosts
                if !savedList.isEmpty {
                    Section(AMRLocalization.string("watch.welcome.saved", en: "Saved Servers", ru: "Сохранённые")) {
                        ForEach(savedList) { host in
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                companionBridge.clearUserDisconnectSuppression()
                                Task { await session.connect(to: host, inviteToken: nil) }
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(host.displayName)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    Text("\(host.effectiveHost):\(host.port)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                // Local Wi-Fi Bonjour discovery
                Section(AMRLocalization.string("watch.welcome.nearby", en: "Nearby on Wi-Fi", ru: "Рядом в Wi-Fi")) {
                    if discovery.servers.isEmpty {
                        switch discovery.state {
                        case .permissionDenied:
                            VStack(alignment: .leading, spacing: 4) {
                                Text(AMRLocalization.string(
                                    "watch.welcome.lan_denied",
                                    en: "Local Network access denied. Enable it in Settings or enter Mac IP.",
                                    ru: "Нет доступа к локальной сети. Включите в Настройках или введите IP Mac."
                                ))
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                            }
                        case .failed(let errMsg):
                            VStack(alignment: .leading, spacing: 6) {
                                Text(errMsg)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.orange)
                                Button(AMRLocalization.string("watch.welcome.rescan", en: "Scan Again", ru: "Повторить поиск")) {
                                    discovery.startBrowsing()
                                }
                                .font(.system(size: 12, weight: .semibold))
                            }
                        case .idle:
                            Button {
                                discovery.startBrowsing()
                            } label: {
                                Label(
                                    AMRLocalization.string("watch.welcome.rescan", en: "Scan Again", ru: "Повторить поиск"),
                                    systemImage: "wifi"
                                )
                                .font(.system(size: 12))
                            }
                        case .browsing:
                            HStack(spacing: 8) {
                                ProgressView()
                                    .frame(width: 14, height: 14)
                                Text(AMRLocalization.string("watch.welcome.searching", en: "Searching LAN…", ru: "Поиск в сети…"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        ForEach(discovery.servers) { server in
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                companionBridge.clearUserDisconnectSuppression()
                                Task {
                                    let profile = await discovery.resolveConnectableProfile(for: server)
                                    await session.connect(to: profile, inviteToken: nil)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(server.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                    if let host = server.resolvedIP ?? server.host {
                                        Text("\(host):\(server.port)")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }

                // Manual IP & Demo Mode
                Section {
                    Button {
                        showManualEntry = true
                    } label: {
                        Label(
                            AMRLocalization.string("watch.welcome.manual_ip", en: "Enter IP Address", ru: "Ввести IP-адрес"),
                            systemImage: "keyboard"
                        )
                        .font(.system(size: 12.5))
                    }

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        companionBridge.clearUserDisconnectSuppression()
                        Task { await session.startDemoMode() }
                    } label: {
                        Label(
                            AMRLocalization.string("watch.welcome.demo", en: "Try Demo Mode", ru: "Демо-режим"),
                            systemImage: "sparkles"
                        )
                        .font(.system(size: 12.5))
                        .foregroundStyle(.cyan)
                    }
                }
            }
            .sheet(isPresented: $showManualEntry) {
                ScrollView {
                    VStack(spacing: 10) {
                        Text(AMRLocalization.string("watch.welcome.ip_prompt", en: "Mac IP or Hostname", ru: "IP или адрес Mac"))
                            .font(.footnote.weight(.semibold))
                        TextField("192.168.1.10", text: $manualAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button(AMRLocalization.string("watch.welcome.connect", en: "Connect", ru: "Подключить")) {
                            let trimmed = manualAddress.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            showManualEntry = false
                            companionBridge.clearUserDisconnectSuppression()
                            Task { await session.connectManual(address: trimmed) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(manualAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding()
                }
            }
        }
        .onAppear {
            if scenePhase == .active {
                discovery.startBrowsing()
            }
        }
        .onDisappear {
            discovery.stopBrowsing()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                discovery.startBrowsing()
            } else {
                discovery.stopBrowsing()
            }
        }
    }

    private var mergedSavedHosts: [HostProfile] {
        var result: [HostProfile] = session.savedProfiles
        if let synced = companionBridge.lastSyncPayload {
            let candidates = ([synced.activeHost].compactMap { $0 }) + synced.savedHosts
            for candidate in candidates {
                let exists = result.contains {
                    $0.id == candidate.id || ($0.effectiveHost == candidate.effectiveHost && $0.port == candidate.port)
                }
                if !exists {
                    result.append(candidate)
                }
            }
        }
        return result
    }
}

/// Displayed when AMRMac awaits one-time manual device approval for Apple Watch.
struct WatchPendingApprovalView: View {
    @Bindable var session: AMRSessionStore
    @Bindable var companionBridge: AMRWatchCompanionBridge
    let profile: HostProfile
    let auth: ClientDeviceAuth

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.yellow)

                Text(AMRLocalization.string("watch.approval.title", en: "Approve on Mac", ru: "Подтвердите на Mac"))
                    .font(.system(size: 14, weight: .semibold))
                    .multilineTextAlignment(.center)

                Text(auth.shortId)
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Text(profile.displayName)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Button {
                    Task { await companionBridge.requestSyncFromPhone(autoConnect: true) }
                } label: {
                    Text(AMRLocalization.string("watch.approval.via_iphone", en: "Auto-Approve via iPhone", ru: "Одобрить через iPhone"))
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    companionBridge.markUserDisconnected()
                    Task { await session.disconnectAndReturnToWelcome() }
                } label: {
                    Text(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"))
                        .font(.system(size: 12))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }
}

/// Displayed during initial handshake or when connection to AMRMac drops.
struct WatchReconnectView: View {
    @Bindable var session: AMRSessionStore
    @Bindable var companionBridge: AMRWatchCompanionBridge
    let state: AMRConnectionState

    private var statusMessage: String {
        switch state {
        case .connecting(let host):
            return AMRLocalization.format("watch.reconnect.connecting", en: "Connecting to %@…", ru: "Подключение к %@…", host.displayName)
        case .authenticating:
            return AMRLocalization.string("watch.reconnect.auth", en: "Authorizing…", ru: "Авторизация…")
        case .reconnecting(_, let attempt, _):
            return AMRLocalization.format("watch.reconnect.attempt", en: "Reconnecting (#%d)…", ru: "Повтор (#%d)…", attempt)
        case .failed(_, let message):
            return message
        default:
            return AMRLocalization.string("watch.reconnect.offline", en: "AMR Server Offline", ru: "Сервер AMR недоступен")
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if case .failed = state {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 24))
                        .foregroundStyle(.orange)
                } else {
                    ProgressView()
                }

                Text(statusMessage)
                    .font(.system(size: 12.5, weight: .medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)

                Button {
                    WKInterfaceDevice.current().play(.click)
                    Task { await session.reconnectNow() }
                } label: {
                    Text(AMRLocalization.string("watch.server.reconnect", en: "Reconnect", ru: "Переподключить"))
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)

                Button(role: .destructive) {
                    companionBridge.markUserDisconnected()
                    Task { await session.disconnectAndReturnToWelcome() }
                } label: {
                    Text(AMRLocalization.string("watch.server.switch", en: "Switch Server", ru: "Сменить сервер"))
                        .font(.system(size: 12))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }
}
