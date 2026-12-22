import AMRKit
import AVFoundation
import SwiftUI
import UIKit

/// Camera-backed QR scanner sheet for AMR invite links (`http://ip:port/?invite=...` or `amr://connect?...`).
public struct QRScannerSheet: View {
    @Environment(\.dismiss) private var dismiss

    public let onScannedInvite: (ParsedQRInvite) -> Void

    @State private var authorizationStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var parseError: String?
    @State private var manualLinkText: String = ""
    @State private var showPasteFallback: Bool = false

    public init(onScannedInvite: @escaping (ParsedQRInvite) -> Void) {
        self.onScannedInvite = onScannedInvite
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                OLEDTheme.canvasBackground.ignoresSafeArea()

                Group {
                    switch authorizationStatus {
                    case .authorized:
                        cameraContent
                    case .notDetermined:
                        ProgressView()
                            .tint(OLEDTheme.primaryText)
                            .task {
                                let granted = await AVCaptureDevice.requestAccess(for: .video)
                                authorizationStatus = granted ? .authorized : .denied
                            }
                    case .denied, .restricted:
                        permissionDeniedContent
                    @unknown default:
                        permissionDeniedContent
                    }
                }
            }
            .navigationTitle(AMRLocalization.string("qr.title", en: "Scan QR Code", ru: "Сканировать QR-код"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showPasteFallback.toggle()
                    } label: {
                        Image(systemName: "link")
                    }
                    .accessibilityLabel(AMRLocalization.string("qr.paste_link", en: "Paste Link", ru: "Вставить ссылку"))
                }
            }
            .alert(
                AMRLocalization.string("qr.paste_alert_title", en: "Paste AMR Invite Link", ru: "Вставьте ссылку AMR"),
                isPresented: $showPasteFallback
            ) {
                TextField(text: $manualLinkText, prompt: Text(verbatim: "http://192.168.1.42:8080/?invite=...")) {
                    EmptyView()
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Button(AMRLocalization.string("common.connect", en: "Connect", ru: "Подключить")) {
                    _ = handleScannedPayload(manualLinkText)
                }
                Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
            }
        }
    }

    private var cameraContent: some View {
        GeometryReader { geo in
            let reticleSize = min(248, max(132, min(geo.size.width - 64, geo.size.height - 176)))
            let isCompactHeight = geo.size.height < 430

            ZStack {
                QRCameraPreviewRepresentable { payload in
                    handleScannedPayload(payload)
                }
                .ignoresSafeArea()

                VStack(spacing: isCompactHeight ? 10 : 16) {
                    Spacer(minLength: 8)

                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(OLEDTheme.brandGradient, lineWidth: 2.5)
                        .frame(width: reticleSize, height: reticleSize)
                        .background(Color.black.opacity(0.08).clipShape(RoundedRectangle(cornerRadius: 28)))

                    Spacer(minLength: 8)

                    VStack(spacing: isCompactHeight ? 6 : 10) {
                        if let parseError {
                            Text(parseError)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                        } else {
                            Text(
                                AMRLocalization.string(
                                    "qr.hint",
                                    en: "Point your camera at the QR code in AMR on your Mac.",
                                    ru: "Наведите камеру на QR-код в окне AMR на вашем Mac."
                                )
                            )
                            .font(.subheadline)
                            .foregroundStyle(OLEDTheme.primaryText.opacity(0.9))
                            .multilineTextAlignment(.center)
                        }

                        if UIPasteboard.general.hasStrings {
                            Button {
                                if let clip = UIPasteboard.general.string {
                                    _ = handleScannedPayload(clip)
                                }
                            } label: {
                                Label(
                                    AMRLocalization.string("qr.use_clipboard", en: "Connect from Clipboard", ru: "Из буфера обмена"),
                                    systemImage: "doc.on.clipboard"
                                )
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 16)
                                .padding(.vertical, isCompactHeight ? 7 : 10)
                            }
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, isCompactHeight ? 10 : 16)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.horizontal, 20)
                    .padding(.bottom, isCompactHeight ? 12 : 28)
                }
            }
        }
    }

    private var permissionDeniedContent: some View {
        VStack(spacing: 18) {
            Image(systemName: "camera.fill")
                .font(.system(size: 42))
                .foregroundStyle(OLEDTheme.brandPink)

            Text(
                AMRLocalization.string(
                    "qr.camera_denied.title",
                    en: "Camera Access Needed",
                    ru: "Нет доступа к камере"
                )
            )
            .font(.title3.weight(.semibold))

            Text(
                AMRLocalization.string(
                    "qr.camera_denied.body",
                    en: "Enable Camera access in Settings to scan your Mac's QR code, or paste the invite link manually.",
                    ru: "Разрешите доступ к камере в Настройках для сканирования QR-кода Mac или вставьте ссылку вручную."
                )
            )
            .font(.subheadline)
            .foregroundStyle(OLEDTheme.secondaryText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)

            HStack(spacing: 12) {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text(AMRLocalization.string("common.open_settings", en: "Open Settings", ru: "Открыть Настройки"))
                        .singleLineNoWrap()
                }
                .buttonStyle(.borderedProminent)
                .tint(OLEDTheme.brandPink)

                Button {
                    showPasteFallback = true
                } label: {
                    Text(AMRLocalization.string("qr.paste_link", en: "Paste Link", ru: "Вставить ссылку"))
                        .singleLineNoWrap()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(24)
    }

    @discardableResult
    private func handleScannedPayload(_ raw: String) -> Bool {
        do {
            let invite = try QRInviteParser.parse(raw)
            HapticsManager.success()
            dismiss()
            onScannedInvite(invite)
            return true
        } catch {
            HapticsManager.warning()
            parseError = error.localizedDescription
            return false
        }
    }
}

private struct QRCameraPreviewRepresentable: UIViewControllerRepresentable {
    let onCodeScanned: (String) -> Bool

    func makeUIViewController(context: Context) -> QRCameraViewController {
        let vc = QRCameraViewController()
        vc.onCodeScanned = onCodeScanned
        return vc
    }

    func updateUIViewController(_ uiViewController: QRCameraViewController, context: Context) {
        uiViewController.onCodeScanned = onCodeScanned
    }
}

/// Serializes `AVCaptureSession` start/stop transitions off the main actor cleanly under Swift 6.
private final class QRCaptureSessionController: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "org.ksholokhov.amr.qr-capture", qos: .userInitiated)

    func startRunning() {
        setRunning(true)
    }

    func stopRunning() {
        setRunning(false)
    }

    private func setRunning(_ shouldRun: Bool) {
        queue.async { [self] in
            if shouldRun, !session.isRunning {
                session.startRunning()
            } else if !shouldRun, session.isRunning {
                session.stopRunning()
            }
        }
    }
}

private final class QRCameraViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCodeScanned: ((String) -> Bool)?

    private let sessionController = QRCaptureSessionController()
    private var captureDevice: AVCaptureDevice?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var isCooldownActive = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        syncPreviewRotation()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isCooldownActive = false
        sessionController.startRunning()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionController.stopRunning()
    }

    private func configureSession() {
        let captureSession = sessionController.session
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              captureSession.canAddInput(input) else {
            return
        }
        self.captureDevice = device

        captureSession.beginConfiguration()
        captureSession.addInput(input)
        let metadataOutput = AVCaptureMetadataOutput()
        guard captureSession.canAddOutput(metadataOutput) else {
            captureSession.commitConfiguration()
            return
        }
        captureSession.addOutput(metadataOutput)
        metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
        if metadataOutput.availableMetadataObjectTypes.contains(.qr) {
            metadataOutput.metadataObjectTypes = [.qr]
        }
        captureSession.commitConfiguration()

        let preview = AVCaptureVideoPreviewLayer(session: captureSession)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        self.previewLayer = preview

        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
        self.rotationCoordinator = coordinator
        applyRotationAngle(coordinator.videoRotationAngleForHorizonLevelPreview)
        self.rotationObservation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelPreview,
            options: [.new]
        ) { [weak self] coord, _ in
            let angle = coord.videoRotationAngleForHorizonLevelPreview
            Task { @MainActor [weak self] in
                self?.applyRotationAngle(angle)
            }
        }
    }

    private func syncPreviewRotation() {
        if let coordinator = rotationCoordinator {
            applyRotationAngle(coordinator.videoRotationAngleForHorizonLevelPreview)
        }
    }

    private func applyRotationAngle(_ angle: CGFloat) {
        guard let connection = previewLayer?.connection,
              connection.isVideoRotationAngleSupported(angle) else {
            return
        }
        connection.videoRotationAngle = angle
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let readable = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = readable.stringValue else {
            return
        }
        Task { @MainActor [weak self] in
            guard let self, !self.isCooldownActive else { return }
            self.isCooldownActive = true
            let accepted = self.onCodeScanned?(value) ?? false
            if !accepted {
                try? await Task.sleep(for: .milliseconds(1200))
                self.isCooldownActive = false
            }
        }
    }
}
