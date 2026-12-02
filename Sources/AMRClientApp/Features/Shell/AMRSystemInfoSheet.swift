import AMRKit
import CoreImage.CIFilterBuiltins
import MusicKit
import SafariServices
import SwiftUI
import UIKit

/// Compact rounded AMR app logo shown top-right opposite the Home header, opening system info & disconnect.
public struct AMRBrandLogoButton: View {
    @Bindable var session: AMRSessionStore
    public let action: () -> Void

    public var body: some View {
        Button {
            HapticsManager.tap()
            action()
        } label: {
            Image("AMRBrandIcon")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                )
                .shadow(color: OLEDTheme.brandPink.opacity(0.25), radius: 8, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AMRLocalization.string("brand.menu", en: "AMR System & Disconnect", ru: "Система AMR и выход"))
    }
}

/// PWA-aligned compact "AMR" brand badge shown when text pill style is requested.
public struct AMRBrandPillButton: View {
    @Bindable var session: AMRSessionStore
    public let action: () -> Void

    private var versionLabel: String {
        if session.isDemoMode {
            return "DEMO"
        }
        let raw = (session.serverInfo?.version ?? session.activeHostProfile?.serverVersion ?? "3.0.0")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "v3.0.0" }
        return raw.lowercased().hasPrefix("v") ? raw : "v\(raw)"
    }

    public var body: some View {
        Button {
            HapticsManager.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(session.isDemoMode ? OLEDTheme.amberWarn : OLEDTheme.emerald)
                    .frame(width: 6.5, height: 6.5)

                Text(verbatim: "AMR")
                    .font(.system(size: 11.5, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(OLEDTheme.primaryText.opacity(0.88))

                Text(verbatim: versionLabel)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(session.isDemoMode ? OLEDTheme.amberWarn : OLEDTheme.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                    )
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(OLEDTheme.surfaceCard, in: Capsule())
            .overlay(Capsule().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(AMRLocalization.string("brand.menu", en: "AMR System & Disconnect", ru: "Система AMR и выход"))
    }
}

/// PWA-faithful modal opened from the top-left `AMR` pill (`#amr-info-popover`).
/// Houses server/device identity, all capability badges, guest QR invite sharing,
/// language selector (EN primary), Lock Screen & Hardware Volume controls, and Disconnect.
public struct AMRSystemInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: AMRSessionStore

    @State private var deviceNameDraft: String = ""
    @State private var isSavingName = false
    @State private var isAuthorizingCatalog = false
    @State private var isRefreshingCatalog = false
    @State private var catalogErrorText: String?
    @State private var safariAuthURL: IdentifiableAuthURL?
    @State private var isGeneratingQR = false
    @State private var qrErrorText: String?
    @State private var selectedLangPref: AMRLanguagePreference = AMRLocalization.languagePreference

    public init(session: AMRSessionStore) {
        self.session = session
    }

    private var shortDeviceID: String {
        if let short = session.deviceAuth?.shortId, !short.isEmpty {
            return short
        }
        return String(session.deviceId.prefix(6)).uppercased()
    }

    private var cleanVersion: String {
        let raw = (session.serverInfo?.version ?? session.activeHostProfile?.serverVersion ?? "3.0.0")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "v3.0.0" }
        return raw.lowercased().hasPrefix("v") ? raw : "v\(raw)"
    }

    public var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    verifiedHeaderCard

                    deviceIdentityCard

                    if session.deviceAuth?.allowDACSelection ?? true {
                        shareGuestAccessCard
                    }

                    cloudCatalogCard

                    systemControlsAndLanguageCard

                    disconnectActionCard
                }
                .padding(16)
            }
            .background(OLEDTheme.pureBlack.ignoresSafeArea())
            .navigationTitle(AMRLocalization.string("system.title", en: "System & Device", ru: "Система и устройство"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AMRLocalization.string("common.done", en: "Done", ru: "Готово")) {
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            deviceNameDraft = session.deviceName
            selectedLangPref = AMRLocalization.languagePreference
        }
        .task {
            await session.refreshCloudCatalogAuth(force: false)
        }
        .onChange(of: session.isCloudCatalogAuthorized) { _, authorized in
            if authorized && safariAuthURL != nil {
                safariAuthURL = nil
            }
        }
        .sheet(item: $safariAuthURL, onDismiss: {
            Task { await session.refreshCloudCatalogAuth(force: true) }
        }) { item in
            SafariAuthSheetView(url: item.url)
                .ignoresSafeArea()
        }
    }

    private var verifiedHeaderCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill((session.isDemoMode ? OLEDTheme.amberWarn : OLEDTheme.emerald).opacity(0.18))
                        .frame(width: 40, height: 40)
                    Image(systemName: session.isDemoMode ? "sparkles" : "checkmark.seal.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(session.isDemoMode ? OLEDTheme.amberWarn : OLEDTheme.emerald)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(verbatim: "AMR Client")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(OLEDTheme.primaryText)
                        Text(verbatim: session.isDemoMode ? "DEMO" : cleanVersion)
                            .font(.caption2.monospaced().weight(.bold))
                            .foregroundStyle(OLEDTheme.cyanICE)
                    }

                    if let host = session.activeHostProfile {
                        Text(verbatim: "\(host.displayName) · \(host.effectiveHost):\(host.port)")
                            .font(.caption)
                            .foregroundStyle(OLEDTheme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }

            if let info = session.serverInfo {
                WrappingPillsLayout(spacing: 6) {
                    capabilityChip(info.isAppleSilicon ? "Apple Silicon" : info.platform, enabled: true)
                    if !info.gitCommit.isEmpty {
                        capabilityChip("Commit \(info.gitCommit)", enabled: true)
                    }
                    if info.aiCuratorEnabled {
                        capabilityChip("Neural Engine AI", enabled: true)
                    }
                }
            }
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private var deviceIdentityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(AMRLocalization.string("system.device", en: "THIS DEVICE", ru: "УСТРОЙСТВО"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.cyanICE)
                Spacer()
                Text(verbatim: "ID: \(shortDeviceID)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.secondaryText)
            }

            HStack(spacing: 8) {
                TextField(
                    AMRLocalization.string("auth.device_name", en: "Device Name", ru: "Имя устройства"),
                    text: $deviceNameDraft
                )
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(OLEDTheme.primaryText)

                Button {
                    isSavingName = true
                    Task {
                        await session.updateDeviceName(deviceNameDraft)
                        isSavingName = false
                    }
                } label: {
                    Text(AMRLocalization.string("common.save", en: "Save", ru: "Сохранить"))
                        .font(.caption.weight(.semibold))
                        .singleLineNoWrap(fixedHorizontal: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(OLEDTheme.brandPink)
                .disabled(isSavingName || deviceNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let auth = session.deviceAuth {
                WrappingPillsLayout(spacing: 6) {
                    capabilityChip(AMRLocalization.string("cap.dac", en: "DAC", ru: "ЦАП"), enabled: auth.allowDACSelection)
                    capabilityChip("DSP", enabled: auth.allowDSPPresetSelection)
                    capabilityChip(AMRLocalization.string("cap.room", en: "Room EQ", ru: "Room EQ"), enabled: auth.allowRoomMeasurement)
                    capabilityChip(AMRLocalization.string("cap.drc", en: "Late-Night", ru: "Ночной DRC"), enabled: auth.allowLateNightMode)
                    capabilityChip(AMRLocalization.string("cap.library", en: "Library", ru: "Медиатека"), enabled: auth.allowLibraryModification)
                }
            }
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private var shareGuestAccessCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(AMRLocalization.string("system.share_qr.header", en: "SHARE GUEST ACCESS", ru: "ПОДЕЛИТЬСЯ ДОСТУПОМ"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.cyanICE)
                Spacer()
                Button {
                    HapticsManager.tap()
                    Task {
                        isGeneratingQR = true
                        qrErrorText = nil
                        do {
                            _ = try await session.requestShareAccessQR()
                        } catch {
                            qrErrorText = error.localizedDescription
                        }
                        isGeneratingQR = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        if isGeneratingQR {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "qrcode")
                        }
                        Text(
                            session.shareAccessQR == nil
                                ? AMRLocalization.string("system.share_qr.generate", en: "Show Invite QR", ru: "Показать QR")
                                : AMRLocalization.string("system.share_qr.refresh", en: "New QR", ru: "Обновить QR")
                        )
                        .font(.caption.weight(.semibold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(OLEDTheme.brandPurple)
                .disabled(isGeneratingQR)
            }

            if let qrErrorText {
                Text(qrErrorText)
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.crimsonLive)
            } else if let qr = session.shareAccessQR {
                VStack(spacing: 10) {
                    if let cgImg = Self.makeQRCodeImage(from: qr.shareURL) {
                        Image(uiImage: cgImg)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 170, height: 170)
                            .padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Text(verbatim: qr.shareURL)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = qr.shareURL
                            HapticsManager.selection()
                            session.toastMessage = AMRLocalization.string("system.share_qr.copied", en: "Invite link copied", ru: "Ссылка скопирована")
                        } label: {
                            Label(AMRLocalization.string("common.copy", en: "Copy Link", ru: "Копировать"), systemImage: "doc.on.doc")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)

                        if let shareURL = URL(string: qr.shareURL) {
                            ShareLink(item: shareURL) {
                                Label(AMRLocalization.string("common.share", en: "Share", ru: "Поделиться"), systemImage: "square.and.arrow.up")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                Text(AMRLocalization.string("system.share_qr.hint", en: "Generate a temporary LAN invite QR so another iPhone or iPad can pair without walking to your Mac.", ru: "Создайте временный QR-код приглашения, чтобы гость подключился прямо с экрана вашего устройства."))
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.secondaryText)
            }
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private static func makeQRCodeImage(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    private func capabilityChip(_ title: String, enabled: Bool) -> some View {
        Text(verbatim: "\(title): \(enabled ? "✓" : "×")")
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(enabled ? OLEDTheme.emerald : OLEDTheme.tertiaryText)
            .singleLineNoWrap(fixedHorizontal: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.05), in: Capsule())
    }

    private var cloudCatalogCard: some View {
        let acc = session.accountStatus
        let tok = session.userTokenStatus
        let isAuthorized = session.isCloudCatalogAuthorized
        let canModify = session.deviceAuth?.allowLibraryModification ?? true
        let regionCode = (tok?.storefront ?? acc?.webStorefront ?? acc?.macCountryCode ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        let statusTint: Color = {
            if isAuthorized && acc?.isTokenExpired != true && acc?.status != "mismatch" {
                return OLEDTheme.emerald
            }
            if acc?.status == "mismatch" {
                return OLEDTheme.crimsonLive
            }
            return OLEDTheme.amberWarn
        }()
        let statusBadgeText: String = {
            if acc?.isTokenExpired == true || acc?.status == "token_expired" {
                return AMRLocalization.string("cloud_auth.badge.expired", en: "EXPIRED", ru: "ТОКЕН ИСТЁК")
            }
            if acc?.status == "mismatch" {
                return AMRLocalization.string("cloud_auth.badge.mismatch", en: "MISMATCH", ru: "НЕСОВПАДЕНИЕ")
            }
            if isAuthorized {
                return AMRLocalization.string("cloud_auth.badge.synced", en: "AUTHORIZED", ru: "АВТОРИЗОВАН")
            }
            return AMRLocalization.string("cloud_auth.badge.required", en: "SIGN IN REQUIRED", ru: "ТРЕБУЕТСЯ ВХОД")
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(AMRLocalization.string("system.cloud_catalog", en: "CLOUD CATALOG", ru: "ОБЛАЧНЫЙ КАТАЛОГ"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.cyanICE)
                    .singleLineNoWrap()

                Spacer(minLength: 8)

                Text(statusBadgeText)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(statusTint)
                    .singleLineNoWrap(fixedHorizontal: true)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(statusTint.opacity(0.14), in: Capsule())
            }

            VStack(spacing: 7) {
                catalogMetaRow(
                    label: AMRLocalization.string("cloud_auth.account", en: "Apple ID (Mac)", ru: "Apple ID (Mac)"),
                    value: acc?.macAppleId ?? "Apple Music",
                    valueColor: OLEDTheme.primaryText
                )

                if !regionCode.isEmpty {
                    catalogMetaRow(
                        label: AMRLocalization.string("cloud_auth.region", en: "Storefront", ru: "Регион"),
                        value: regionCode,
                        valueColor: OLEDTheme.primaryText
                    )
                }

                if let acc {
                    catalogMetaRow(
                        label: AMRLocalization.string("cloud_auth.subscription", en: "Subscription", ru: "Подписка"),
                        value: acc.isSubscriptionActive
                            ? AMRLocalization.string("cloud_auth.sub.active", en: "Active", ru: "Активна")
                            : AMRLocalization.string("cloud_auth.sub.inactive", en: "Inactive", ru: "Не активна"),
                        valueColor: acc.isSubscriptionActive ? OLEDTheme.emerald : OLEDTheme.amberWarn
                    )
                }

                if let sync = session.cloudSyncStatus {
                    catalogMetaRow(
                        label: AMRLocalization.string("cloud_auth.icloud_sync", en: "Cloud Sync", ru: "Облачная синхронизация"),
                        value: sync.enabled
                            ? AMRLocalization.string("cloud_auth.sync.on", en: "Enabled", ru: "Включена")
                            : AMRLocalization.string("cloud_auth.sync.off", en: "Disabled", ru: "Отключена"),
                        valueColor: sync.enabled ? OLEDTheme.emerald : OLEDTheme.secondaryText
                    )
                }
            }

            if let detailMsg = catalogErrorText ?? (!isAuthorized ? acc?.message : nil),
               !detailMsg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(detailMsg)
                    .font(.caption)
                    .foregroundStyle(catalogErrorText != nil ? OLEDTheme.crimsonLive : OLEDTheme.secondaryText)
            }

            if !canModify {
                Text(
                    AMRLocalization.string(
                        "cloud_auth.permission_hint",
                        en: "Catalog authorization changes are disabled for this device in Mac settings.",
                        ru: "Изменение авторизации каталога отключено для этого устройства в настройках Mac."
                    )
                )
                .font(.caption)
                .foregroundStyle(OLEDTheme.amberWarn)
            }

            HStack(spacing: 8) {
                if !isAuthorized || acc?.isTokenExpired == true || acc?.status == "mismatch" {
                    Button {
                        HapticsManager.tap()
                        Task { await authorizeCloudCatalog() }
                    } label: {
                        HStack(spacing: 6) {
                            if isAuthorizingCatalog {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.white)
                            } else {
                                Image(systemName: "apple.logo")
                                    .font(.caption.weight(.semibold))
                            }
                            Text(AMRLocalization.string("cloud_auth.sign_in", en: "Sign In", ru: "Войти через Apple ID"))
                                .font(.caption.weight(.semibold))
                                .singleLineNoWrap(fixedHorizontal: true)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(OLEDTheme.crimsonLive)
                    .disabled(isAuthorizingCatalog || !canModify)
                } else {
                    Button(role: .destructive) {
                        HapticsManager.tap()
                        Task { await signOutCatalog() }
                    } label: {
                        Label(
                            AMRLocalization.string("cloud_auth.sign_out", en: "Sign Out", ru: "Выйти"),
                            systemImage: "person.crop.circle.badge.minus"
                        )
                        .font(.caption.weight(.semibold))
                        .singleLineNoWrap(fixedHorizontal: true)
                    }
                    .buttonStyle(.bordered)
                    .tint(OLEDTheme.crimsonLive)
                    .disabled(isAuthorizingCatalog || !canModify)
                }

                Button {
                    HapticsManager.tap()
                    Task {
                        isRefreshingCatalog = true
                        catalogErrorText = nil
                        await session.refreshCloudCatalogAuth(force: true)
                        isRefreshingCatalog = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        if isRefreshingCatalog {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                        }
                        Text(AMRLocalization.string("cloud_auth.refresh", en: "Refresh", ru: "Проверить"))
                            .font(.caption.weight(.semibold))
                            .singleLineNoWrap(fixedHorizontal: true)
                    }
                }
                .buttonStyle(.bordered)
                .tint(OLEDTheme.primaryText)
                .disabled(isRefreshingCatalog)

                if session.cloudSyncStatus?.enabled == true || session.isDemoMode {
                    Button {
                        HapticsManager.tap()
                        Task { await session.triggerCloudSyncNow() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "icloud.and.arrow.up")
                                .font(.caption.weight(.semibold))
                            Text(AMRLocalization.string("cloud_auth.sync_now", en: "Sync Cloud", ru: "Синхр."))
                                .font(.caption.weight(.semibold))
                                .singleLineNoWrap(fixedHorizontal: true)
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(OLEDTheme.cyanICE)
                }

                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private func catalogMetaRow(label: String, value: String, valueColor: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(OLEDTheme.secondaryText)
                .singleLineNoWrap()
            Spacer(minLength: 8)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(valueColor)
                .singleLineNoWrap()
        }
    }

    private func authorizeCloudCatalog() async {
        isAuthorizingCatalog = true
        catalogErrorText = nil
        defer { isAuthorizingCatalog = false }

        if session.isDemoMode {
            try? await session.submitCloudCatalogUserToken("demo-user-token")
            return
        }

        let authStatus = await MusicAuthorization.request()
        if authStatus == .authorized {
            do {
                let devToken = try await session.fetchAppleMusicDeveloperToken()
                let provider = MusicUserTokenProvider()
                let userToken = try await provider.userToken(for: devToken, options: .ignoreCache)
                if !userToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    try await session.submitCloudCatalogUserToken(userToken)
                    return
                }
            } catch {
                // Fall back to Mac-hosted MusicKit JS Safari flow.
            }
        }

        do {
            let redirectURL = try await session.prepareCloudCatalogAuthRedirectURL()
            safariAuthURL = IdentifiableAuthURL(url: redirectURL)
        } catch {
            catalogErrorText = error.localizedDescription
        }
    }

    private func signOutCatalog() async {
        isAuthorizingCatalog = true
        catalogErrorText = nil
        defer { isAuthorizingCatalog = false }
        do {
            try await session.signOutCloudCatalog()
        } catch {
            catalogErrorText = error.localizedDescription
        }
    }

    private var systemControlsAndLanguageCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(AMRLocalization.string("system.prefs.header", en: "CONTROLS & LANGUAGE", ru: "УПРАВЛЕНИЕ И ЯЗЫК"))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(OLEDTheme.cyanICE)

            VStack(alignment: .leading, spacing: 6) {
                Text(AMRLocalization.string("system.language", en: "Interface Language", ru: "Язык интерфейса"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OLEDTheme.primaryText)

                Picker("", selection: $selectedLangPref) {
                    Text("English").tag(AMRLanguagePreference.en)
                    Text("Русский").tag(AMRLanguagePreference.ru)
                    Text(AMRLocalization.string("system.lang.auto", en: "System", ru: "Системный")).tag(AMRLanguagePreference.auto)
                }
                .pickerStyle(.segmented)
                .onChange(of: selectedLangPref) { _, newValue in
                    HapticsManager.selection()
                    session.setLanguagePreference(newValue)
                }
            }

            Divider().background(OLEDTheme.hairlineBorder)

            Toggle(
                isOn: Binding(
                    get: { session.preferLockScreenControls },
                    set: { newValue in
                        Task { await session.updateLockScreenControls(newValue) }
                    }
                )
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AMRLocalization.string("system.lock_screen", en: "Lock Screen, Dynamic Island & AirPods", ru: "Экран блокировки, Dynamic Island и AirPods"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OLEDTheme.primaryText)
                    Text(AMRLocalization.string("system.lock_screen_desc", en: "Interactive playback buttons in Live Activities & Control Center.", ru: "Интерактивные кнопки в Live Activities и Пункте управления."))
                        .font(.caption)
                        .foregroundStyle(OLEDTheme.secondaryText)
                }
            }
            .tint(OLEDTheme.emerald)

            Divider().background(OLEDTheme.hairlineBorder)

            Toggle(
                isOn: Binding(
                    get: { session.preferHardwareVolumeControls },
                    set: { newValue in
                        Task { await session.updateHardwareVolumeControls(newValue) }
                    }
                )
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(AMRLocalization.string("system.hw_volume", en: "Hardware Volume Buttons", ru: "Аппаратные кнопки громкости"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OLEDTheme.primaryText)
                    Text(AMRLocalization.string("system.hw_volume_desc", en: "Step Mac or external TCP amplifier volume using side +/- buttons while AMR Client is open.", ru: "Регулировать громкость усилителя или Mac боковыми кнопками при открытом приложении."))
                        .font(.caption)
                        .foregroundStyle(OLEDTheme.secondaryText)
                }
            }
            .tint(OLEDTheme.emerald)
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private var disconnectActionCard: some View {
        Button(role: .destructive) {
            HapticsManager.tap()
            dismiss()
            Task {
                if session.isDemoMode {
                    await session.exitDemoMode()
                } else {
                    await session.disconnectAndReturnToWelcome()
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.subheadline.weight(.semibold))
                Text(
                    session.isDemoMode
                        ? AMRLocalization.string("demo.exit", en: "Exit Demo Mode", ru: "Выйти из Демо-режима")
                        : AMRLocalization.string("menu.disconnect", en: "Disconnect / Switch Mac", ru: "Выйти и сменить Mac")
                )
                .font(.subheadline.weight(.semibold))
                .singleLineNoWrap()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
        .buttonStyle(.borderedProminent)
        .tint(OLEDTheme.crimsonLive.opacity(0.22))
        .foregroundStyle(OLEDTheme.crimsonLive)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.crimsonLive.opacity(0.40), lineWidth: 1)
        )
    }
}

private struct IdentifiableAuthURL: Identifiable {
    let id = UUID()
    let url: URL
}

private struct SafariAuthSheetView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
