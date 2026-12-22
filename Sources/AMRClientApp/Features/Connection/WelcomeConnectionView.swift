import AMRKit
import SwiftUI
import UIKit

/// Clean OLED + Liquid Glass first-launch connection screen.
/// Keeps discovery manual until the user taps "Find on Local Network" so iOS prompts
/// Local Network permission intentionally, and keeps App Store Demo Mode cleanly inside `(i)`
/// plus a 5-tap gesture on the AMR logo.
public struct WelcomeConnectionView: View {
    @Bindable var session: AMRSessionStore

    @State private var showQRScanner = false
    @State private var showManualEntry = false
    @State private var showAboutSheet = false
    @State private var showLocalDiscoveryList = false
    @State private var showSlowDiscoveryHint = false
    @State private var logoTapCount = 0
    @State private var manualHostText = ""
    @State private var manualPortText = "8080"
    @State private var manualNameText = ""

    public init(session: AMRSessionStore) {
        self.session = session
    }

    public var body: some View {
        ZStack {
            AmbientBackdropView(style: .minimalHeader, intensity: 0.08)

            GeometryReader { geo in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 28) {
                        Spacer(minLength: 28)

                        headerHeroSection

                        if !session.savedProfiles.isEmpty {
                            savedServersSection
                        }

                        primaryActionsSection

                        if showLocalDiscoveryList {
                            localDiscoveryResultsSection
                        }

                        if let error = session.bannerError {
                            Text(error)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                        }

                        Spacer(minLength: 24)

                        manualEntryFooter
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                HapticsManager.tap()
                showAboutSheet = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(OLEDTheme.primaryText.opacity(0.85))
                    .frame(width: 40, height: 40)
            }
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(.top, 12)
            .padding(.trailing, 20)
            .accessibilityLabel(AMRLocalization.string("welcome.about", en: "About & Demo Mode", ru: "О приложении и Демо"))
        }
        .sheet(isPresented: $showQRScanner) {
            QRScannerSheet { invite in
                Task {
                    await session.connect(invite: invite)
                }
            }
        }
        .sheet(isPresented: $showAboutSheet) {
            AboutAndDemoSheet(
                onStartDemo: {
                    showAboutSheet = false
                    Task {
                        await session.startDemoMode()
                    }
                }
            )
            .presentationDetents([.medium, .large])
            .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $showManualEntry) {
            ManualConnectSheet(
                host: $manualHostText,
                port: $manualPortText,
                name: $manualNameText,
                onConnect: {
                    let port = Int(manualPortText.trimmingCharacters(in: .whitespaces)) ?? 8080
                    let address = manualHostText
                    let friendlyName = manualNameText
                    showManualEntry = false
                    Task {
                        await session.connectManual(address: address, port: port, name: friendlyName)
                    }
                }
            )
            .presentationDetents([.medium, .large])
        }
    }

    private var headerHeroSection: some View {
        VStack(spacing: 16) {
            Image("AMRBrandIcon")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(OLEDTheme.hairlineStroke, lineWidth: 1)
                )
                .shadow(color: OLEDTheme.brandPink.opacity(0.35), radius: 28, y: 10)
                .onTapGesture {
                    logoTapCount += 1
                    if logoTapCount >= 5 {
                        logoTapCount = 0
                        HapticsManager.success()
                        Task {
                            await session.startDemoMode()
                        }
                    } else {
                        HapticsManager.selection()
                    }
                }

            VStack(spacing: 8) {
                Text(verbatim: "AMR Client")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(OLEDTheme.primaryText)

                Text(
                    AMRLocalization.string(
                        "welcome.subtitle",
                        en: "Audio & Music Remote for Mac",
                        ru: "Пульт для Audio & Music Remote на Mac"
                    )
                )
                .font(.subheadline)
                .foregroundStyle(OLEDTheme.secondaryText)
                .multilineTextAlignment(.center)
            }
        }
    }

    private var savedServersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(
                AMRLocalization.string(
                    "welcome.saved_macs",
                    en: "Saved Macs",
                    ru: "Сохранённые Mac"
                )
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(OLEDTheme.tertiaryText)
            .textCase(.uppercase)

            ForEach(session.savedProfiles) { profile in
                HStack(spacing: 12) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(OLEDTheme.brandCyan)
                        .frame(width: 34, height: 34)
                        .background(OLEDTheme.brandCyan.opacity(0.14), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(OLEDTheme.primaryText)
                        Text(verbatim: "\(profile.effectiveHost):\(profile.port)")
                            .font(.caption)
                            .foregroundStyle(OLEDTheme.secondaryText)
                    }

                    Spacer()

                    Button {
                        HapticsManager.tap()
                        Task {
                            await session.connect(to: profile)
                        }
                    } label: {
                        Text(AMRLocalization.string("common.connect", en: "Connect", ru: "Подключить"))
                            .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(OLEDTheme.brandPink)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contextMenu {
                    Button(role: .destructive) {
                        Task { await session.forgetHost(profile) }
                    } label: {
                        Label(
                            AMRLocalization.string("welcome.forget_mac", en: "Forget Mac", ru: "Забыть Mac"),
                            systemImage: "trash"
                        )
                    }
                }
            }
        }
    }

    private var primaryActionsSection: some View {
        GlassEffectContainer(spacing: 14) {
            VStack(spacing: 14) {
                Button {
                    HapticsManager.tap()
                    showLocalDiscoveryList = true
                    session.bonjourService.startBrowsing()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 18, weight: .semibold))
                        Text(
                            AMRLocalization.string(
                                "welcome.find_lan",
                                en: "Find on Local Network",
                                ru: "Найти в локальной сети"
                            )
                        )
                        .font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(OLEDTheme.primaryText.opacity(0.55))
                    }
                    .foregroundStyle(OLEDTheme.primaryText)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 17)
                }
                .glassEffect(.regular.tint(OLEDTheme.brandPink.opacity(0.28)).interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                Button {
                    HapticsManager.tap()
                    showQRScanner = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 18, weight: .semibold))
                        Text(
                            AMRLocalization.string(
                                "welcome.scan_qr",
                                en: "Scan QR Code",
                                ru: "Сканировать QR-код"
                            )
                        )
                        .font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(OLEDTheme.primaryText.opacity(0.55))
                    }
                    .foregroundStyle(OLEDTheme.primaryText)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 17)
                }
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private var localDiscoveryResultsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(
                    AMRLocalization.string(
                        "welcome.discovered_title",
                        en: "Local Network",
                        ru: "Локальная сеть"
                    )
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(OLEDTheme.tertiaryText)
                .textCase(.uppercase)

                Spacer()

                if case .browsing = session.bonjourService.state {
                    ProgressView()
                        .controlSize(.small)
                        .tint(OLEDTheme.primaryText)
                }
            }

            switch session.bonjourService.state {
            case .permissionDenied:
                VStack(alignment: .leading, spacing: 10) {
                    Text(
                        AMRLocalization.string(
                            "welcome.lan_denied",
                            en: "Local Network access is turned off for AMR Client. Enable it in Settings or scan the Mac's QR code.",
                            ru: "Доступ к локальной сети запрещён для AMR Client. Включите его в Настройках или отсканируйте QR-код на Mac."
                        )
                    )
                    .font(.footnote)
                    .foregroundStyle(OLEDTheme.secondaryText)

                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Text(AMRLocalization.string("common.open_settings", en: "Open Settings", ru: "Открыть Настройки"))
                            .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(OLEDTheme.brandPink)
                }
                .padding(14)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            case .failed(let message):
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding(12)

            case .idle, .browsing:
                if session.bonjourService.servers.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(
                            AMRLocalization.string(
                                "welcome.searching_hint",
                                en: "Searching for AMR Server on your Wi-Fi network…",
                                ru: "Поиск AMR Server в вашей сети Wi-Fi…"
                            )
                        )
                        .font(.footnote)
                        .foregroundStyle(OLEDTheme.secondaryText)

                        if showSlowDiscoveryHint {
                            Text(
                                AMRLocalization.string(
                                    "welcome.mac_lan_permission_hint",
                                    en: "Not showing up? On your Mac open System Settings → Privacy & Security → Local Network and enable Audio & Music Remote, or connect by IP / QR.",
                                    ru: "Mac не появляется? Откройте на Mac: Системные настройки → Конфиденциальность и безопасность → Локальная сеть и включите Audio & Music Remote, либо подключитесь по IP / QR."
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(OLEDTheme.tertiaryText)

                            Button {
                                HapticsManager.tap()
                                showManualEntry = true
                            } label: {
                                Text(
                                    AMRLocalization.string(
                                        "welcome.manual_address",
                                        en: "Enter address manually",
                                        ru: "Ввести адрес вручную"
                                    )
                                )
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(OLEDTheme.brandPink)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .task(id: session.bonjourService.state) {
                        showSlowDiscoveryHint = false
                        guard case .browsing = session.bonjourService.state else { return }
                        try? await Task.sleep(for: .seconds(3))
                        guard !Task.isCancelled else { return }
                        showSlowDiscoveryHint = session.bonjourService.servers.isEmpty
                    }
                } else {
                    ForEach(session.bonjourService.servers) { server in
                        Button {
                            HapticsManager.tap()
                            Task {
                                let profile = await session.bonjourService.resolveConnectableProfile(for: server)
                                await session.connect(to: profile)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "macmini.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(OLEDTheme.brandPink)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(server.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(OLEDTheme.primaryText)
                                    Text(verbatim: "\(server.resolvedIP ?? server.host ?? "local"):\(server.port)")
                                        .font(.caption)
                                        .foregroundStyle(OLEDTheme.secondaryText)
                                }

                                Spacer()

                                if let version = server.version {
                                    Text(verbatim: "v\(version)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(OLEDTheme.tertiaryText)
                                }

                                Image(systemName: "arrow.right.circle.fill")
                                    .foregroundStyle(OLEDTheme.brandPink)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        }
                        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }
        }
    }

    private var manualEntryFooter: some View {
        Button {
            HapticsManager.tap()
            showManualEntry = true
        } label: {
            Text(
                AMRLocalization.string(
                    "welcome.manual_address",
                    en: "Enter address manually",
                    ru: "Ввести адрес вручную"
                )
            )
            .font(.footnote.weight(.medium))
            .foregroundStyle(OLEDTheme.secondaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }
}

private struct ManualConnectSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var host: String
    @Binding var port: String
    @Binding var name: String
    let onConnect: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section(
                    header: Text(AMRLocalization.string("manual.section_server", en: "Mac Server Address", ru: "Адрес сервера Mac")),
                    footer: Text(AMRLocalization.string("manual.footer_hint", en: "Enter your Mac's local IP address (e.g. 192.168.1.42) or Bonjour hostname (e.g. studio.local).", ru: "Укажите локальный IP-адрес Mac (например 192.168.1.42) или имя .local."))
                ) {
                    TextField(text: $host, prompt: Text(verbatim: "192.168.1.42")) {
                        EmptyView()
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    TextField(AMRLocalization.string("manual.port", en: "Port (8080)", ru: "Порт (8080)"), text: $port)
                        .keyboardType(.numberPad)
                    TextField(AMRLocalization.string("manual.name_optional", en: "Friendly Name (optional)", ru: "Название (необязательно)"), text: $name)
                }
            }
            .navigationTitle(AMRLocalization.string("welcome.manual_address.nav", en: "Manual Address", ru: "Адрес вручную"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AMRLocalization.string("common.connect", en: "Connect", ru: "Подключить")) {
                        onConnect()
                    }
                    .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct AboutAndDemoSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onStartDemo: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Image("AMRBrandIcon")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 68, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(spacing: 8) {
                    Text(verbatim: "AMR Client")
                        .font(.headline)
                    Text(
                        AMRLocalization.string(
                            "about.description",
                            en: "Control bit-perfect playback, DAC output, DSP oversampling, room calibration, amplifier volume, and AI curation on your Mac.",
                            ru: "Управляйте bit-perfect воспроизведением, ЦАП, DSP-фильтрами, рум-коррекцией, громкостью усилителя и ИИ-куратором на вашем Mac."
                        )
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(
                        AMRLocalization.string(
                            "about.demo_caption",
                            en: "No Mac nearby right now? Launch the interactive Demo Mode with simulated Studio Mac, USB DAC, 32-band RTA, and sample playlists.",
                            ru: "Нет Mac под рукой? Запустите интерактивный Демо-режим с симуляцией Studio Mac, USB ЦАП, 32-полосным RTA и тестовыми плейлистами."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Button {
                        HapticsManager.success()
                        onStartDemo()
                    } label: {
                        Label(
                            AMRLocalization.string("about.try_demo", en: "Explore in Demo Mode", ru: "Попробовать в Демо-режиме"),
                            systemImage: "sparkles"
                        )
                        .font(.subheadline.weight(.semibold))
                        .singleLineNoWrap()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(OLEDTheme.brandPink)
                }
                .padding(16)
                .background(OLEDTheme.subtleFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                )

                Spacer()
            }
            .padding(22)
            .navigationTitle(AMRLocalization.string("about.title", en: "About AMR Client", ru: "О приложении"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AMRLocalization.string("common.done", en: "Done", ru: "Готово")) {
                        dismiss()
                    }
                }
            }
        }
    }
}
