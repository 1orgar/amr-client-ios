import AMRKit
import SwiftUI

/// Screen shown after connecting to an AMRMac instance until the Mac owner clicks "Approve"
/// or the user scans an invite QR code.
public struct PendingAuthorizationView: View {
    @Bindable var session: AMRSessionStore
    public let profile: HostProfile
    public let auth: ClientDeviceAuth

    @State private var editedDeviceName: String
    @State private var showQRScanner = false

    public init(session: AMRSessionStore, profile: HostProfile, auth: ClientDeviceAuth) {
        self.session = session
        self.profile = profile
        self.auth = auth
        _editedDeviceName = State(initialValue: session.deviceName)
    }

    public var body: some View {
        let trimmedName = editedDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let isNameUnchanged = trimmedName == session.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)

        ZStack {
            AmbientBackdropView(style: .minimalHeader, intensity: 0.07)

            GeometryReader { geo in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        Spacer(minLength: 12)

                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(OLEDTheme.brandPink)

                        VStack(spacing: 8) {
                            Text(
                                AMRLocalization.string(
                                    "auth.pending.title",
                                    en: "Approve on Mac",
                                    ru: "Подтвердите на Mac"
                                )
                            )
                            .font(.title2.weight(.bold))

                            Text(
                                AMRLocalization.format(
                                    "auth.pending.subtitle",
                                    en: "Allow this device in AMR Server on \"%@\" using the pairing code below:",
                                    ru: "Разрешите это устройство в AMR Server на «%@» по коду ниже:",
                                    profile.displayName
                                )
                            )
                            .font(.subheadline)
                            .foregroundStyle(OLEDTheme.secondaryText)
                            .multilineTextAlignment(.center)
                        }

                        VStack(spacing: 6) {
                            Text(AMRLocalization.string("auth.pairing_code", en: "Device Code", ru: "Код устройства"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(OLEDTheme.tertiaryText)
                                .textCase(.uppercase)

                            Text(auth.shortId)
                                .font(.system(size: 38, weight: .bold, design: .monospaced))
                                .tracking(4)
                                .foregroundStyle(OLEDTheme.primaryText)
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 20)
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                        VStack(alignment: .leading, spacing: 8) {
                            Text(AMRLocalization.string("auth.device_name", en: "Device Name", ru: "Имя устройства"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(OLEDTheme.tertiaryText)

                            HStack(spacing: 10) {
                                TextField(text: $editedDeviceName, prompt: Text(verbatim: "iPhone")) {
                                    EmptyView()
                                }
                                .textFieldStyle(.plain)
                                .foregroundStyle(OLEDTheme.primaryText)
                                .submitLabel(.done)
                                .onSubmit {
                                    saveName()
                                }

                                Button {
                                    saveName()
                                } label: {
                                    Text(AMRLocalization.string("common.save", en: "Save", ru: "Сохранить"))
                                        .singleLineNoWrap(fixedHorizontal: true)
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                                .disabled(trimmedName.isEmpty || isNameUnchanged)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .padding(.horizontal, 6)

                        Button {
                            showQRScanner = true
                        } label: {
                            Label(
                                AMRLocalization.string("auth.scan_invite_qr", en: "Scan Invite QR Instead", ru: "Или сканировать QR-код"),
                                systemImage: "qrcode.viewfinder"
                            )
                            .font(.subheadline.weight(.semibold))
                            .singleLineNoWrap()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                        }
                        .glassEffect(.regular.interactive(), in: .capsule)

                        Spacer(minLength: 12)

                        Button {
                            Task {
                                await session.disconnectAndReturnToWelcome()
                            }
                        } label: {
                            Text(AMRLocalization.string("auth.switch_mac", en: "Choose Another Mac", ru: "Выбрать другой Mac"))
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(OLEDTheme.secondaryText)
                        }
                        .padding(.bottom, 12)
                    }
                    .padding(24)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
            }
        }
        .amrModalToastOverlay(session: session)
        .sheet(isPresented: $showQRScanner) {
            QRScannerSheet { invite in
                Task {
                    await session.connect(invite: invite)
                }
            }
        }
    }

    private func saveName() {
        let trimmed = editedDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticsManager.tap()
        Task {
            await session.updateDeviceName(trimmed)
            session.toastMessage = AMRLocalization.string("system.device_name_saved", en: "Device name updated", ru: "Имя устройства сохранено")
        }
    }
}
