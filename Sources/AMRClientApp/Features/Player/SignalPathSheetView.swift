import AMRKit
import SwiftUI
import UniformTypeIdentifiers

/// Authentic AMR Signal Path & Playback Pipeline Inspector matching `AMRMac` Desktop/Web:
/// Bit-Perfect Verified Card -> Source Specs -> CoreAudio DSP & Playback Engine Controls -> Output DAC ->
/// External Amp -> WLED Ambilight -> Room Auto-PEQ 64-Bit (with Live Mic Calibration) -> vDSP FFT RTA -> EBU R128 / Phase Meter.
public struct SignalPathSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var session: AMRSessionStore

    private enum SignalPathTab: String, CaseIterable, Identifiable {
        case path
        case dsp
        case analysis

        var id: String { rawValue }

        var title: String {
            switch self {
            case .path:
                return AMRLocalization.string("signal.tab.path", en: "Path & Output", ru: "Тракт и Выход")
            case .dsp:
                return AMRLocalization.string("signal.tab.dsp", en: "DSP & Room", ru: "DSP и Комната")
            case .analysis:
                return AMRLocalization.string("signal.tab.analysis", en: "Analysis", ru: "Анализ")
            }
        }
    }

    @State private var selectedTab: SignalPathTab = .path
    @State private var calibrator = RoomMicrophoneCalibrator()
    @State private var showAudioFileImporter = false
    @State private var showRenameProfileAlert = false
    @State private var renameProfileDraft = ""
    @State private var showDeleteProfileConfirm = false
    @State private var sheetContainerWidth: CGFloat = 0

    // DSP A / B / Bypass Quick Compare & Blind Test State
    @State private var dspSlotAPresetId: String = ""
    @State private var dspSlotBPresetId: String = ""
    @State private var isBlindCompareActive: Bool = false
    @State private var blindSwapAB: Bool = false
    @State private var blindRevealedSlot: String? = nil

    // Auto-PEQ Quick Profile A / B Compare State
    @State private var roomSlotAProfileId: String = ""
    @State private var roomSlotBProfileId: String = ""

    // Progressive Disclosure State (keeps DSP & Room tab calm by default)
    @State private var showDspABCompare: Bool = false
    @State private var showMasteringAndDRC: Bool = false
    @State private var showRoomABCompare: Bool = false

    public init(session: AMRSessionStore) {
        self.session = session
    }

    private var isBitPerfect: Bool {
        session.playerStatus.isBitPerfect ?? true
    }

    private var isNetworkDspOutput: Bool {
        session.isNetworkDSPCapableOutput
    }

    private var isTrueNativeDsd: Bool {
        session.isTrueNativeDSDOutput
    }

    private var isSdmLink: Bool {
        session.isActiveOutputSDMLink
    }

    private var sdmModeLabel: String {
        let raw: String
        if let dsp = session.dspSettings, !dsp.sdmLinkTransport.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            raw = dsp.sdmLinkTransport
        } else {
            raw = session.audioDevices?.currentDevice?.sdmLinkTransport ?? "udp-iso"
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "tcp" ? "TCP" : "UDP-ISO"
    }

    private var sdmWireLabel: String {
        let raw = [
            session.dspSettings?.sdmLinkWireFormat,
            session.playerStatus.upnpDsdContainer,
            session.dspSettings?.upnpDsdContainer,
            session.audioDevices?.currentDevice?.preferredDSDContainer
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first { !$0.isEmpty } ?? (isTrueNativeDsd ? "dsd_u32_be" : "s32_le")
        return raw.uppercased()
    }

    /// Effective DSD rate multiplier derived from live output sample rate (reflecting server step-down e.g. DSD256->128/64).
    private var effectiveDsdMult: Int {
        let outRate = session.dspSettings?.outputSampleRate ?? session.playerStatus.dspOutputSampleRate ?? 0
        if outRate >= 2_822_400 {
            let base: Double = (outRate % 48_000 == 0 && outRate % 44_100 != 0) ? 48_000.0 : 44_100.0
            let raw = Int((Double(outRate) / base).rounded())
            if [64, 128, 256, 512, 1024].contains(raw) {
                return raw
            }
        }
        return session.dspSettings?.dsdRate ?? 256
    }

    private var uses48kDsdGrid: Bool {
        let srcHz = session.playerStatus.sourceSampleRate ?? Int(session.playerStatus.audioDeviceSampleRate ?? 44_100)
        guard srcHz > 0 && srcHz % 48_000 == 0 else { return false }
        let policy = (session.dspSettings?.clockPolicy ?? "").lowercased()
        if policy == "forcedualgriddop" || policy == "force_dual_grid_dop" {
            return true
        }
        return (policy.isEmpty || policy == "adaptivedualgrid" || policy == "adaptive_dual_grid") && isTrueNativeDsd
    }

    private var dsdGridBaseHz: Int {
        uses48kDsdGrid ? 48_000 : 44_100
    }

    private var liveSignalRateLabel: String {
        let dsp = session.dspSettings
        let dspMode = (dsp?.mode ?? session.playerStatus.dspMode ?? "passthrough").lowercased()
        let isBlockedNet = dsp?.isBlockedNetworkDevice ?? ((session.playerStatus.isDlnaActive == true) && !isNetworkDspOutput)
        let isEngineActive = (dspMode == "sdm_dop" || dspMode == "hq_nos_pcm")
            && (dsp?.isRunning ?? true)
            && !isBlockedNet
        if isEngineActive {
            if dspMode == "sdm_dop" {
                let dsdMult = effectiveDsdMult
                return isTrueNativeDsd ? "Native DSD\(dsdMult)" : "DoP DSD\(dsdMult)"
            }
            let carrierOrOut: Int = {
                if let c = dsp?.dopCarrierRate, c > 0 { return c }
                if let o = dsp?.outputSampleRate, o > 0 { return o }
                if let p = session.playerStatus.dspOutputSampleRate, p > 0 { return p }
                return 705_600
            }()
            return AMRLocalization.format(
                "signal.topo.nos_rate",
                en: "%.1f kHz NOS",
                ru: "%.1f кГц NOS",
                Double(carrierOrOut) / 1000.0
            )
        }
        let bits = session.playerStatus.audioDeviceBitDepth ?? session.playerStatus.sourceBitDepth ?? 24
        let rateHz = Int(session.playerStatus.audioDeviceSampleRate ?? Double(session.playerStatus.sourceSampleRate ?? 48_000))
        return AMRLocalization.format(
            "unit.bits_khz",
            en: "%d-bit / %.1f kHz",
            ru: "%d-бит / %.1f кГц",
            bits,
            Double(rateHz) / 1000.0
        )
    }

    private var canSelectDAC: Bool {
        session.deviceAuth?.allowDACSelection ?? true
    }

    private var canSelectDSP: Bool {
        session.deviceAuth?.allowDSPPresetSelection ?? true
    }

    private var canMeasureRoom: Bool {
        session.deviceAuth?.allowRoomMeasurement ?? true
    }

    private var canControlLateNight: Bool {
        session.deviceAuth?.allowLateNightMode ?? true
    }

    public var body: some View {
        let useTwoColumns = horizontalSizeClass == .regular && sheetContainerWidth >= 820

        NavigationStack {
            VStack(spacing: 0) {
                signalPathTabHeaderBar
                Divider().background(OLEDTheme.hairlineBorder)

                ScrollView {
                    Group {
                        switch selectedTab {
                        case .path:
                            leftPipelineColumn
                        case .dsp:
                            if useTwoColumns {
                                HStack(alignment: .top, spacing: 18) {
                                    dspControlStack
                                        .frame(maxWidth: .infinity)
                                    roomAutoPEQCard
                                        .frame(maxWidth: .infinity)
                                }
                            } else {
                                VStack(spacing: 16) {
                                    dspControlStack
                                    roomAutoPEQCard
                                }
                            }
                        case .analysis:
                            Group {
                                if useTwoColumns {
                                    HStack(alignment: .top, spacing: 18) {
                                        SignalPathSpectralVerifierSection(session: session)
                                            .frame(maxWidth: .infinity)
                                        SignalPathMasteringDynamicsSection(session: session)
                                            .frame(maxWidth: .infinity)
                                    }
                                } else {
                                    VStack(spacing: 16) {
                                        SignalPathSpectralVerifierSection(session: session)
                                        SignalPathMasteringDynamicsSection(session: session)
                                    }
                                }
                            }
                            .amrObserveSpectralRTA(session: session)
                        }
                    }
                    .padding(16)
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if abs(sheetContainerWidth - newWidth) > 0.5 {
                    sheetContainerWidth = newWidth
                }
            }
            .background(OLEDTheme.canvasBackground.ignoresSafeArea())
            .navigationTitle(AMRLocalization.string("signal.title", en: "Signal Path", ru: "Тракт сигнала"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AMRLocalization.string("common.done", en: "Done", ru: "Готово")) {
                        if calibrator.isRunning {
                            calibrator.cancelCalibration(using: session)
                        }
                        dismiss()
                    }
                }
            }
        }
        .amrModalToastOverlay(session: session)
        .task {
            await session.loadSignalPathTopology(force: true)
            seedABCompareSlotsIfNeeded()
        }
        .onChange(of: session.dspSettings?.presets.count ?? 0) { _, _ in
            seedABCompareSlotsIfNeeded()
        }
        .onChange(of: session.roomAcousticState?.profiles.count ?? 0) { _, _ in
            seedABCompareSlotsIfNeeded()
        }
        .onDisappear {
            if calibrator.isRunning {
                calibrator.cancelCalibration(using: session)
            }
        }
        .fileImporter(
            isPresented: $showAudioFileImporter,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let fileURL = urls.first else { return }
            Task {
                let accessed = fileURL.startAccessingSecurityScopedResource()
                defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: fileURL), !data.isEmpty {
                    _ = await session.uploadRoomMeasurementAudioFile(
                        data: data,
                        filename: fileURL.lastPathComponent
                    )
                }
            }
        }
        .alert(
            AMRLocalization.string("room.rename.title", en: "Rename Room Profile", ru: "Переименовать профиль АЧХ"),
            isPresented: $showRenameProfileAlert
        ) {
            TextField(AMRLocalization.string("room.rename.placeholder", en: "Profile Name", ru: "Название профиля"), text: $renameProfileDraft)
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
            Button(AMRLocalization.string("common.save", en: "Save", ru: "Сохранить")) {
                if let profId = session.roomAcousticState?.activeProfile?.id {
                    let targetName = renameProfileDraft
                    Task { await session.renameRoomProfile(id: profId, newName: targetName) }
                }
            }
        }
        .confirmationDialog(
            AMRLocalization.string("room.delete.confirm", en: "Delete active Room Auto-PEQ profile?", ru: "Удалить выбранный профиль Room Auto-PEQ?"),
            isPresented: $showDeleteProfileConfirm,
            titleVisibility: .visible
        ) {
            Button(AMRLocalization.string("room.delete_profile", en: "Delete Profile", ru: "Удалить профиль"), role: .destructive) {
                if let profId = session.roomAcousticState?.activeProfile?.id {
                    Task { await session.deleteRoomProfile(id: profId) }
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
        }
    }

    // MARK: - Top Tab Bar & Live Chain Overview

    private var signalPathTabHeaderBar: some View {
        let formatLabel = liveSignalRateLabel
        let dspMode = (session.dspSettings?.mode ?? session.playerStatus.dspMode ?? "passthrough").lowercased()
        let isDspOn = (dspMode == "sdm_dop" || dspMode == "hq_nos_pcm") && (session.dspSettings?.isRunning ?? true)
        let isRoomOn = session.roomAcousticState?.enabled == true
        let isDrcOn = session.lateNightDRC?.enabled == true

        return VStack(spacing: 8) {
            Picker("", selection: $selectedTab) {
                ForEach(SignalPathTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 6) {
                specPill(
                    formatLabel,
                    fg: isDspOn ? OLEDTheme.violetDSP : OLEDTheme.emerald,
                    bg: (isDspOn ? OLEDTheme.violetDSP : OLEDTheme.emerald).opacity(0.15),
                    mono: true
                )
                if isRoomOn {
                    specPill("AUTO-PEQ", fg: OLEDTheme.emerald, bg: OLEDTheme.emerald.opacity(0.14), mono: true)
                }
                if isDrcOn {
                    specPill("DRC", fg: OLEDTheme.amberWarn, bg: OLEDTheme.amberWarn.opacity(0.14), mono: true)
                }
                if session.playerStatus.isExternalAmpActive {
                    let ampOn = session.playerStatus.ampPoweredOn != false && session.playerStatus.ampConnected == true
                    specPill(
                        ampOn ? "AMP ON" : "AMP STBY",
                        fg: ampOn ? OLEDTheme.emerald : OLEDTheme.amberWarn,
                        bg: (ampOn ? OLEDTheme.emerald : OLEDTheme.amberWarn).opacity(0.14),
                        mono: true
                    )
                }
                Spacer(minLength: 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(OLEDTheme.canvasBackground)
    }

    // MARK: - DSP & Room Tab: Primary Preset First + Progressive Disclosure for A/B & Mastering

    private var dspControlStack: some View {
        VStack(spacing: 14) {
            dspPresetAndMasteringCard
            dspABCompareCard
        }
    }

    private func seedABCompareSlotsIfNeeded() {
        if let dsp = session.dspSettings {
            let selectable = dsp.presets.filter { session.canSelectDSPPreset($0) }
            let nonPassthrough = selectable.filter { $0.mode.lowercased() != "passthrough" }
            if dspSlotAPresetId.isEmpty || !selectable.contains(where: { $0.id == dspSlotAPresetId }) {
                dspSlotAPresetId = nonPassthrough.first(where: { $0.mode.lowercased() == "hq_nos_pcm" })?.id
                    ?? nonPassthrough.first?.id
                    ?? selectable.first?.id
                    ?? ""
            }
            if dspSlotBPresetId.isEmpty || !selectable.contains(where: { $0.id == dspSlotBPresetId }) || dspSlotBPresetId == dspSlotAPresetId {
                dspSlotBPresetId = nonPassthrough.first(where: { $0.id != dspSlotAPresetId && $0.mode.lowercased() == "sdm_dop" })?.id
                    ?? nonPassthrough.first(where: { $0.id != dspSlotAPresetId })?.id
                    ?? selectable.first(where: { $0.id != dspSlotAPresetId })?.id
                    ?? dspSlotAPresetId
            }
        }
        if let room = session.roomAcousticState, !room.profiles.isEmpty {
            if roomSlotAProfileId.isEmpty || !room.profiles.contains(where: { $0.id == roomSlotAProfileId }) {
                roomSlotAProfileId = room.activeProfile?.id ?? room.profiles.first?.id ?? ""
            }
            if roomSlotBProfileId.isEmpty || !room.profiles.contains(where: { $0.id == roomSlotBProfileId }) || roomSlotBProfileId == roomSlotAProfileId {
                roomSlotBProfileId = room.profiles.first(where: { $0.id != roomSlotAProfileId })?.id ?? roomSlotAProfileId
            }
        }
    }

    @ViewBuilder
    private var dspABCompareCard: some View {
        if let dsp = session.dspSettings, !dsp.presets.isEmpty {
            let selectable = dsp.presets.filter { session.canSelectDSPPreset($0) }
            let canCompare = canSelectDSP && !dsp.isBlockedNetworkDevice && (dsp.usbDacAvailable || isNetworkDspOutput) && selectable.count >= 2
            let passthroughPreset = selectable.first(where: { $0.mode.lowercased() == "passthrough" })
            let effectiveAId = isBlindCompareActive && blindSwapAB ? dspSlotBPresetId : dspSlotAPresetId
            let effectiveBId = isBlindCompareActive && blindSwapAB ? dspSlotAPresetId : dspSlotBPresetId
            let presetA = selectable.first(where: { $0.id == effectiveAId })
            let presetB = selectable.first(where: { $0.id == effectiveBId })
            let currentId = dsp.configuredPresetId.isEmpty ? dsp.activePresetId : dsp.configuredPresetId
            let isAActive = (presetA?.id == currentId)
            let isBActive = (presetB?.id == currentId) && !isAActive
            let isBypassActive = (passthroughPreset?.id == currentId) || dsp.mode.lowercased() == "passthrough"

            VStack(alignment: .leading, spacing: 10) {
                Button {
                    HapticsManager.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        showDspABCompare.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(OLEDTheme.violetDSP)
                        Text(AMRLocalization.string("dsp.ab.header", en: "INSTANT A / B COMPARE", ru: "МГНОВЕННОЕ СРАВНЕНИЕ A / B"))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(OLEDTheme.violetDSP)
                        if isBlindCompareActive {
                            specPill(
                                AMRLocalization.string("dsp.ab.blind_on", en: "Blind ON", ru: "Слепой ВКЛ"),
                                fg: OLEDTheme.amberWarn,
                                bg: OLEDTheme.amberWarn.opacity(0.14),
                                mono: true
                            )
                        }
                        Spacer()
                        Image(systemName: showDspABCompare ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showDspABCompare {
                HStack(spacing: 8) {
                    Spacer()
                    Button {
                        HapticsManager.selection()
                        if isBlindCompareActive {
                            isBlindCompareActive = false
                            blindRevealedSlot = nil
                        } else {
                            blindSwapAB = Bool.random()
                            blindRevealedSlot = nil
                            isBlindCompareActive = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isBlindCompareActive ? "eye.slash.fill" : "eye")
                                .font(.system(size: 10, weight: .bold))
                            Text(
                                isBlindCompareActive
                                    ? AMRLocalization.string("dsp.ab.blind_on", en: "Blind ON", ru: "Слепой ВКЛ")
                                    : AMRLocalization.string("dsp.ab.blind", en: "Blind Test", ru: "Слепой тест")
                            )
                            .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(isBlindCompareActive ? OLEDTheme.amberWarn : OLEDTheme.secondaryText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            (isBlindCompareActive ? OLEDTheme.amberWarn : Color.white).opacity(0.12),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canCompare)
                }

                HStack(spacing: 8) {
                    abCompareButton(
                        badge: isBlindCompareActive ? "? A" : "A",
                        subtitle: isBlindCompareActive ? AMRLocalization.string("dsp.ab.hidden", en: "Hidden", ru: "Скрыто") : (presetA?.name ?? "—"),
                        isActive: isAActive,
                        tint: OLEDTheme.cyanICE
                    ) {
                        if let presetA {
                            HapticsManager.transportAction()
                            Task { await session.selectDSPPreset(presetA) }
                        }
                    }
                    .disabled(!canCompare || presetA == nil)

                    abCompareButton(
                        badge: isBlindCompareActive ? "? B" : "B",
                        subtitle: isBlindCompareActive ? AMRLocalization.string("dsp.ab.hidden", en: "Hidden", ru: "Скрыто") : (presetB?.name ?? "—"),
                        isActive: isBActive,
                        tint: OLEDTheme.violetDSP
                    ) {
                        if let presetB {
                            HapticsManager.transportAction()
                            Task { await session.selectDSPPreset(presetB) }
                        }
                    }
                    .disabled(!canCompare || presetB == nil)

                    abCompareButton(
                        badge: "0 dB",
                        subtitle: AMRLocalization.string("dsp.ab.bypass", en: "Bypass", ru: "Байпас"),
                        isActive: isBypassActive,
                        tint: OLEDTheme.emerald
                    ) {
                        if let passthroughPreset {
                            HapticsManager.transportAction()
                            Task { await session.selectDSPPreset(passthroughPreset) }
                        }
                    }
                    .disabled(!canCompare || passthroughPreset == nil)
                }

                if isBlindCompareActive {
                    HStack(spacing: 8) {
                        if let revealed = blindRevealedSlot {
                            Text(verbatim: revealed)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(OLEDTheme.emerald)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(AMRLocalization.string("dsp.ab.blind_hint", en: "Listen to ? A and ? B, then tap Reveal to see which preset you chose.", ru: "Послушайте ? A и ? B, затем нажмите «Раскрыть», чтобы узнать выбранный пресет."))
                                .font(.caption2)
                                .foregroundStyle(OLEDTheme.tertiaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 6)
                        Button {
                            HapticsManager.selection()
                            let labelA = presetA?.name ?? "—"
                            let labelB = presetB?.name ?? "—"
                            let activeTag = isAActive ? "A" : (isBActive ? "B" : "Bypass")
                            blindRevealedSlot = "A = \(labelA) • B = \(labelB) (\(activeTag))"
                        } label: {
                            Text(AMRLocalization.string("dsp.ab.reveal", en: "Reveal", ru: "Раскрыть"))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.black)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(OLEDTheme.amberWarn, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                } else if canCompare {
                    let slotANodes: [AMRStableMenuNode] = selectable.map { preset in
                        .item(id: preset.id, title: preset.name, isSelected: preset.id == dspSlotAPresetId)
                    }
                    let slotBNodes: [AMRStableMenuNode] = selectable.map { preset in
                        .item(id: preset.id, title: preset.name, isSelected: preset.id == dspSlotBPresetId)
                    }
                    HStack(spacing: 8) {
                        AMRStableNativeMenuButton(
                            nodes: slotANodes,
                            onSelect: { chosenId in
                                dspSlotAPresetId = chosenId
                            }
                        ) {
                            HStack(spacing: 4) {
                                Text("A:")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(OLEDTheme.cyanICE)
                                Text(presetA?.name ?? "—")
                                    .font(.caption2)
                                    .foregroundStyle(OLEDTheme.secondaryText)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(OLEDTheme.tertiaryText)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity)
                            .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                        }

                        AMRStableNativeMenuButton(
                            nodes: slotBNodes,
                            onSelect: { chosenId in
                                dspSlotBPresetId = chosenId
                            }
                        ) {
                            HStack(spacing: 4) {
                                Text("B:")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(OLEDTheme.violetDSP)
                                Text(presetB?.name ?? "—")
                                    .font(.caption2)
                                    .foregroundStyle(OLEDTheme.secondaryText)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(OLEDTheme.tertiaryText)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity)
                            .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                }
            }
            .padding(14)
            .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(showDspABCompare ? OLEDTheme.violetDSP.opacity(0.28) : OLEDTheme.hairlineBorder, lineWidth: 1)
            )
            .opacity(canCompare ? 1.0 : 0.55)
        }
    }

    private func abCompareButton(
        badge: String,
        subtitle: String,
        isActive: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(verbatim: badge)
                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                    .foregroundStyle(isActive ? Color.black : tint)
                Text(verbatim: subtitle)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isActive ? Color.black.opacity(0.82) : OLEDTheme.secondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
            .background(
                isActive ? tint : tint.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(tint.opacity(isActive ? 0.9 : 0.32), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var dspPresetAndMasteringCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AMRLocalization.string("signal.dsp_card.header", en: "64-BIT DSP, MASTERING & DRC", ru: "64-БИТ DSP, МАСТЕРИНГ И DRC"))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(OLEDTheme.secondaryText)

            if let dsp = session.dspSettings, !dsp.presets.isEmpty {
                let canUsePresetPicker = canSelectDSP && !dsp.isBlockedNetworkDevice && (dsp.usbDacAvailable || isNetworkDspOutput)
                let isUnsavedOrCustomActive = dsp.activePresetId == "unsaved_custom"
                    || !dsp.presets.contains { $0.id == dsp.activePresetId || $0.name == dsp.activePresetName }
                let selectorDisplayText = isUnsavedOrCustomActive ? "✏️ \(dsp.activePresetName)" : dsp.activePresetName
                VStack(alignment: .leading, spacing: 5) {
                    Text(AMRLocalization.string("signal.dsp_preset", en: "DSP Preset", ru: "Пресет DSP"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(OLEDTheme.secondaryText)

                    let presetNodes: [AMRStableMenuNode] = dsp.presets.map { preset in
                        let eligible = session.canSelectDSPPreset(preset)
                        let labelTitle = preset.isBuiltIn ? preset.name : "★ \(preset.name)"
                        let selected = preset.id == dsp.activePresetId || preset.name == dsp.activePresetName
                        return .item(
                            id: preset.id,
                            title: labelTitle,
                            isSelected: selected,
                            isDisabled: !eligible
                        )
                    }
                    AMRStableNativeMenuButton(
                        nodes: presetNodes,
                        isDisabled: !canUsePresetPicker,
                        onSelect: { chosenId in
                            if let preset = dsp.presets.first(where: { $0.id == chosenId }) {
                                Task { await session.selectDSPPreset(preset) }
                            }
                        }
                    ) {
                        selectorLabel(text: selectorDisplayText)
                    }
                    .opacity(canUsePresetPicker ? 1.0 : 0.55)

                    if dsp.isBlockedNetworkDevice {
                        Text(
                            AMRLocalization.string(
                                "dsp.blocked_network_device",
                                en: "This network streamer operates in native PCM/DLNA mode — 64-bit DSD & HQ NOS modulation is unavailable.",
                                ru: "Этот сетевой стример работает в режиме PCM/DLNA — 64-битная модуляция DSD и HQ NOS недоступна."
                            )
                        )
                        .font(.caption2)
                        .foregroundStyle(OLEDTheme.amberWarn)
                        .fixedSize(horizontal: false, vertical: true)
                    } else if !dsp.usbDacAvailable && !isNetworkDspOutput {
                        if !dsp.unselectedUsbDacName.isEmpty {
                            Text(
                                AMRLocalization.format(
                                    "dsp.unselected_usb_dac",
                                    en: "External DAC “%@” is connected, but not selected as Default Output — select it below to unlock DSD & HQ NOS.",
                                    ru: "Внешний ЦАП «%@» подключён, но не выбран устройством вывода — выберите его ниже для разблокировки DSD и HQ NOS.",
                                    dsp.unselectedUsbDacName
                                )
                            )
                            .font(.caption2)
                            .foregroundStyle(OLEDTheme.amberWarn)
                            .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(
                                AMRLocalization.string(
                                    "dsp.no_external_dac",
                                    en: "No external USB DAC or Native-DSD UPnP/SDM-Link endpoint selected.",
                                    ru: "Не выбран внешний USB ЦАП или сетевой эндпоинт с поддержкой Native DSD / SDM-Link."
                                )
                            )
                            .font(.caption2)
                            .foregroundStyle(OLEDTheme.tertiaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    } else if !dsp.activePresetSubtitle.isEmpty {
                        Text(dsp.activePresetSubtitle)
                            .font(.caption2)
                            .foregroundStyle(OLEDTheme.tertiaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if session.masteringRestoration != nil || session.lateNightDRC != nil {
                let activeTags: [String] = {
                    var tags: [String] = []
                    if session.masteringRestoration?.declipEnabled == true { tags.append("DE-CLIP") }
                    if session.masteringRestoration?.deesserEnabled == true { tags.append("DE-ESS") }
                    if session.lateNightDRC?.enabled == true { tags.append("DRC") }
                    return tags
                }()

                Divider().background(OLEDTheme.hairlineBorder)

                Button {
                    HapticsManager.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        showMasteringAndDRC.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(AMRLocalization.string("signal.mastering_drc_group", en: "Mastering & Late Night DRC", ru: "Мастеринг и Ночной режим (DRC)"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(OLEDTheme.primaryText)
                        Spacer(minLength: 6)
                        if activeTags.isEmpty {
                            specPill(
                                AMRLocalization.string("signal.badge_bit_perfect", en: "100% Bit-Perfect", ru: "100% Bit-Perfect"),
                                fg: OLEDTheme.emerald,
                                bg: OLEDTheme.emerald.opacity(0.12),
                                mono: true
                            )
                        } else {
                            specPill(
                                activeTags.joined(separator: " · "),
                                fg: OLEDTheme.amberWarn,
                                bg: OLEDTheme.amberWarn.opacity(0.15),
                                mono: true
                            )
                        }
                        Image(systemName: showMasteringAndDRC ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showMasteringAndDRC {
                    if let mastering = session.masteringRestoration {
                        let bitPerfectBadge = AMRLocalization.string("signal.badge_bit_perfect", en: "100% Bit-Perfect", ru: "100% Bit-Perfect")
                        masteringPickerRow(
                            title: AMRLocalization.string("signal.declipper", en: "⚡️ De-Clipper Restoration", ru: "⚡️ Реставратор клиппинга (De-Clipper)"),
                            badge: mastering.declipEnabled ? mastering.declipMode.uppercased() : bitPerfectBadge,
                            badgeActive: mastering.declipEnabled,
                            currentId: mastering.declipMode,
                            options: mastering.declipModes,
                            isEnabled: canSelectDSP
                        ) { chosenId in
                            Task { await session.setMasteringDeclipMode(chosenId) }
                        }

                        masteringPickerRow(
                            title: AMRLocalization.string("signal.deesser", en: "💎 Weiss De-Esser", ru: "💎 Де-эссер (Weiss De-Esser)"),
                            badge: mastering.deesserEnabled ? mastering.deesserMode.uppercased() : bitPerfectBadge,
                            badgeActive: mastering.deesserEnabled,
                            currentId: mastering.deesserMode,
                            options: mastering.deesserModes,
                            isEnabled: canSelectDSP
                        ) { chosenId in
                            Task { await session.setMasteringDeesserMode(chosenId) }
                        }
                    }

                    if let drc = session.lateNightDRC {
                        let bitPerfectBadge = AMRLocalization.string("signal.badge_bit_perfect", en: "100% Bit-Perfect", ru: "100% Bit-Perfect")
                        masteringPickerRow(
                            title: AMRLocalization.string("signal.drc", en: "🌙 Late Night Mode (DRC)", ru: "🌙 Ночной режим (DRC)"),
                            badge: drc.enabled ? drc.mode.uppercased() : bitPerfectBadge,
                            badgeActive: drc.enabled,
                            currentId: drc.mode,
                            options: drc.modes,
                            isEnabled: canControlLateNight
                        ) { chosenId in
                            Task { await session.setLateNightDRCMode(chosenId) }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    // MARK: - Left Column: Audio Pipeline Nodes

    private var leftPipelineColumn: some View {
        let beforeDacNodes = session.signalPathTopology.enabledNodes(for: .beforeDac)
        let afterDacNodes = session.signalPathTopology.enabledNodes(for: .afterDac)
        let afterAmpNodes = session.signalPathTopology.enabledNodes(for: .afterAmp)

        let shouldShowVerifiedBanner: Bool = {
            let dspMode = (session.dspSettings?.mode ?? session.playerStatus.dspMode ?? "passthrough").lowercased()
            let isLocalDspActive = (dspMode == "sdm_dop" || dspMode == "hq_nos_pcm")
                && (session.dspSettings?.isRunning ?? true)
                && !(session.dspSettings?.isBlockedNetworkDevice ?? false)
            let spec = session.liveSpectralAnalysis ?? session.playerStatus.spectralAnalysis
            let verdictLower = spec?.verdict.lowercased() ?? ""
            let isSpectralFake = (spec?.isEnabled == true) && (spec?.isAuthentic == false || verdictLower.contains("upsampled") || verdictLower.contains("lossy") || verdictLower.contains("fake"))
            let isZeroPad = (spec?.isEnabled == true) && (spec?.isZeroPadded == true)
            if isLocalDspActive
                && !session.playerStatus.isSpatialAtmos
                && !session.playerStatus.isInsufficientDsd
                && !isSpectralFake
                && !isZeroPad {
                return false
            }
            return true
        }()

        return VStack(spacing: 0) {
            if shouldShowVerifiedBanner {
                verifiedSummaryBanner
                    .padding(.bottom, session.needsHiResBridgeDriver ? 10 : 14)
            }

            if session.needsHiResBridgeDriver {
                hiresBridgeDriverWarningBanner
                    .padding(.bottom, 14)
            }

            sourceNodeCard
            nodeConnector(activeColor: isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE)

            engineAndPlaybackControlsCard

            ForEach(beforeDacNodes) { node in
                nodeConnector(activeColor: OLEDTheme.cyanICE)
                customTopologyStageCard(node: node, isDigital: true)
            }

            nodeConnector(activeColor: isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE)
            outputDACNodeCard

            ForEach(afterDacNodes) { node in
                nodeConnector(activeColor: OLEDTheme.violetDSP)
                customTopologyStageCard(node: node, isDigital: false)
            }

            if session.playerStatus.isExternalAmpActive {
                let overrideAmp = session.signalPathTopology.ampNameOverride.trimmingCharacters(in: .whitespacesAndNewlines)
                let rawAmp = (session.playerStatus.ampBrandName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let fallbackAmp = AMRLocalization.string("amp.default_name", en: "Amplifier", ru: "Усилитель")
                let resolvedAmpName = !overrideAmp.isEmpty ? overrideAmp : (!rawAmp.isEmpty ? rawAmp : fallbackAmp)
                nodeConnector(activeColor: (session.playerStatus.ampConnected == true) ? OLEDTheme.emerald : OLEDTheme.amberWarn)
                amplifierNodeCard(name: resolvedAmpName)
            }

            ForEach(afterAmpNodes) { node in
                nodeConnector(activeColor: OLEDTheme.violetDSP)
                customTopologyStageCard(node: node, isDigital: false)
            }
        }
    }

    private func customTopologyStageCard(node: SignalPathCustomNode, isDigital: Bool) -> some View {
        let accent = isDigital ? OLEDTheme.cyanICE : OLEDTheme.violetDSP
        let customNote = node.details.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultDesc: String = {
            if isDigital {
                return AMRLocalization.format(
                    "signal.topo.digital_stage_rate",
                    en: "Digital stage • %@",
                    ru: "Цифровой каскад • %@",
                    liveSignalRateLabel
                )
            }
            if node.role == .dac {
                return AMRLocalization.format(
                    "signal.topo.dac_stage_rate",
                    en: "D/A Conversion • %@",
                    ru: "Цифро-аналоговое преобразование • %@",
                    liveSignalRateLabel
                )
            }
            return AMRLocalization.string(
                "signal.topo.analog_stage",
                en: "Analog signal stage",
                ru: "Аналоговый каскад тракта"
            )
        }()
        let detailLine = customNote.isEmpty ? defaultDesc : "\(defaultDesc) • \(customNote)"

        return signalNodeCard(
            badge: node.role.badgeLabel,
            formatTag: node.connection.isEmpty ? node.role.defaultConnection : node.connection,
            formatColor: accent,
            dotColor: accent,
            title: node.name
        ) {
            Text(detailLine)
                .font(.caption)
                .foregroundStyle(OLEDTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hiresBridgeDriverWarningBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(OLEDTheme.amberWarn)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(
                    AMRLocalization.string(
                        "signal.hires_bridge.title",
                        en: "AMR Hi-Res Driver Required (192/384 kHz)",
                        ru: "Требуется драйвер AMR Hi-Res (192/384 кГц)"
                    )
                )
                .font(.caption.weight(.bold))
                .foregroundStyle(OLEDTheme.amberWarn)

                Text(
                    AMRLocalization.string(
                        "signal.hires_bridge.desc",
                        en: "Install the AMR Hi-Res virtual audio driver on your Mac (Settings → Hybrid DSP) to route local USB DSD DoP & HQ NOS PCM streams.",
                        ru: "Установите виртуальный драйвер AMR Hi-Res на Mac (Настройки → Hybrid DSP) для вывода DSD DoP и HQ NOS PCM на локальный USB ЦАП."
                    )
                )
                .font(.caption2)
                .foregroundStyle(OLEDTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(OLEDTheme.amberWarn.opacity(0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(OLEDTheme.amberWarn.opacity(0.36), lineWidth: 1)
        )
    }

    private var verifiedSummaryBanner: some View {
        let status = session.playerStatus
        let isAtmos = status.isSpatialAtmos
        let isInsufficientDsd = status.isInsufficientDsd
        let spec = session.liveSpectralAnalysis ?? status.spectralAnalysis
        let verdictLower = spec?.verdict.lowercased() ?? ""
        let isSpectralFake = (spec?.isEnabled == true && spec?.verdict != "analyzing")
            && (spec?.isAuthentic == false || verdictLower.contains("upsampled") || verdictLower.contains("lossy") || verdictLower.contains("fake"))
        let isZeroPad = (spec?.isEnabled == true && spec?.verdict != "analyzing") && (spec?.isZeroPadded == true)

        let bannerTint: Color = {
            if isSpectralFake { return OLEDTheme.crimsonLive }
            if isAtmos || isInsufficientDsd || isZeroPad { return OLEDTheme.amberWarn }
            return isBitPerfect ? OLEDTheme.emerald : OLEDTheme.violetDSP
        }()
        let bannerIcon: String = {
            if isSpectralFake { return "exclamationmark.octagon.fill" }
            if isAtmos || isInsufficientDsd || isZeroPad { return "exclamationmark.triangle.fill" }
            return isBitPerfect ? "checkmark.seal.fill" : "waveform.path.ecg"
        }()
        let bannerTitle: String = {
            if isAtmos {
                return AMRLocalization.string("signal.banner.atmos", en: "Dolby Atmos Downmix (48 kHz)", ru: "Даунмикс Dolby Atmos (48 кГц)")
            }
            if isSpectralFake {
                return AMRLocalization.string("signal.banner.spectral_warn", en: "Non-Authentic Hi-Res / Upsampled Source", ru: "Признаки апсэмплинга / потерь")
            }
            if isZeroPad {
                return AMRLocalization.string("signal.banner.zeropad", en: "Zero-Padded 16-Bit in 24-Bit Container", ru: "16-бит в 24-битном контейнере (Zero-Pad)")
            }
            if isInsufficientDsd {
                return AMRLocalization.string("signal.banner.insuff_dsd", en: "DSD Rate Step-Down Active", ru: "Снижение кратности DSD")
            }
            return isBitPerfect
                ? AMRLocalization.string("signal.banner.bitperfect", en: "Bit-Perfect Verified", ru: "Bit-Perfect подтверждён")
                : AMRLocalization.string("signal.banner.dsp", en: "64-Bit Studio Processing Active", ru: "Активна 64-битная студийная обработка")
        }()
        let bannerDesc: String = {
            if isAtmos {
                return AMRLocalization.string(
                    "signal.desc.atmos",
                    en: "Apple Music is streaming lossy E-AC-3 Dolby Atmos downmixed to 48 kHz stereo. Disable Dolby Atmos in AMR / Apple Music on Mac for lossless ALAC.",
                    ru: "Apple Music отдаёт сжатый E-AC-3 Dolby Atmos с даунмиксом в 48 кГц стерео. Отключите Dolby Atmos в AMR / Apple Music на Mac для чистого Lossless ALAC."
                )
            }
            if isSpectralFake {
                return spec?.verdictDescription.isEmpty == false
                    ? (spec?.verdictDescription ?? "")
                    : AMRLocalization.string(
                        "signal.desc.spectral_warn",
                        en: "Spectral integrity check detected band-limiting or lossy transcoding in the master stream.",
                        ru: "Спектральный анализ обнаружил ограничение полосы или транскодирование с потерями в исходном потоке."
                    )
            }
            if isZeroPad {
                return AMRLocalization.string(
                    "signal.desc.zeropad",
                    en: "Lower 8 LSB bits carry zero energy — effective dynamic resolution is 16-bit.",
                    ru: "Младшие 8 бит контейнера пусты — фактическая разрядность мастер-потока составляет 16 бит."
                )
            }
            if isInsufficientDsd {
                return AMRLocalization.string(
                    "signal.desc.insuff_dsd",
                    en: "Current DAC or transport bandwidth is limiting DSD rate below the optimal multiplier for this source.",
                    ru: "Пропускная способность ЦАП или транспорта ограничивает кратность DSD ниже оптимальной для этого источника."
                )
            }
            return isBitPerfect
                ? AMRLocalization.string("signal.desc.bitperfect", en: "DAC clock is hardware-locked to the stream. Zero sample-rate or bit-depth degradation.", ru: "Частота ЦАП аппаратно синхронизирована с потоком. Деградация разрядности исключена.")
                : AMRLocalization.string("signal.desc.dsp", en: "High-precision 64-bit floating-point pipeline active before DAC hardware output.", ru: "Активен 64-битный тракт обработки перед выводом на аппаратный ЦАП.")
        }()

        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(bannerTint.opacity(0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: bannerIcon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(bannerTint)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(bannerTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(bannerTint)

                Text(bannerDesc)
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(bannerTint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(bannerTint.opacity(0.28), lineWidth: 1)
        )
    }

    private var sourceNodeCard: some View {
        let rate = session.playerStatus.sourceSampleRate ?? Int(session.playerStatus.audioDeviceSampleRate ?? 48000)
        let bits = session.playerStatus.sourceBitDepth ?? session.playerStatus.audioDeviceBitDepth ?? 24
        let kbps = session.playerStatus.sourceBitRate
        let qualityRaw = session.playerStatus.audioQuality
        let isPendingFormat = session.playerStatus.isAwaitingFormatDetection
        let isAtmos = session.playerStatus.isSpatialAtmos
        let isLossy = !isPendingFormat && (isAtmos || qualityRaw.localizedCaseInsensitiveContains("AAC") || qualityRaw.localizedCaseInsensitiveContains("MP3"))
        let formatLabel: String = {
            if isPendingFormat {
                let trimmed = qualityRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty
                    ? AMRLocalization.string("signal.format.detecting", en: "Detecting Format…", ru: "Определение формата…")
                    : trimmed
            }
            if isAtmos { return "Dolby Atmos" }
            if qualityRaw.localizedCaseInsensitiveContains("FLAC") { return "FLAC Lossless" }
            if qualityRaw.localizedCaseInsensitiveContains("WAV") { return "WAV PCM" }
            if qualityRaw.localizedCaseInsensitiveContains("AIFF") { return "AIFF PCM" }
            if qualityRaw.localizedCaseInsensitiveContains("DSD") { return "DSD" }
            if qualityRaw.localizedCaseInsensitiveContains("AAC") { return "AAC" }
            if qualityRaw.localizedCaseInsensitiveContains("MP3") { return "MP3" }
            return "ALAC Lossless"
        }()
        let sourceTitle = (session.playerStatus.track?.isLocal == true)
            ? AMRLocalization.string("signal.source.local_or_am", en: "Apple Music Library", ru: "Медиатека Apple Music")
            : "Apple Music"
        let sourceColor: Color = isPendingFormat ? OLEDTheme.secondaryText : (isLossy ? OLEDTheme.amberWarn : OLEDTheme.emerald)

        return signalNodeCard(
            badge: AMRLocalization.string("signal.node.source", en: "SOURCE", ru: "ИСТОЧНИК"),
            formatTag: formatLabel,
            formatColor: sourceColor,
            dotColor: sourceColor,
            title: sourceTitle
        ) {
            WrappingPillsLayout(spacing: 6) {
                specPill(
                    isPendingFormat
                        ? AMRLocalization.string("signal.pill.detecting", en: "ANALYZING", ru: "АНАЛИЗ")
                        : (isAtmos
                            ? AMRLocalization.string("signal.pill.atmos_downmix", en: "DOLBY ATMOS (DOWNMIX)", ru: "ДАУНМИКС DOLBY ATMOS")
                            : (isLossy ? AMRLocalization.string("signal.pill.lossy", en: "LOSSY", ru: "С ПОТЕРЯМИ") : "LOSSLESS")),
                    fg: sourceColor,
                    bg: sourceColor.opacity(0.13)
                )
                if isAtmos {
                    specPill(
                        AMRLocalization.string("unit.kbps_eac3", en: "E-AC-3 ~768 kbps", ru: "E-AC-3 ~768 кбит/с"),
                        fg: OLEDTheme.amberWarn,
                        bg: OLEDTheme.amberWarn.opacity(0.13),
                        mono: true
                    )
                }
                specPill(
                    AMRLocalization.format("unit.bits_khz", en: "%d-bit / %.1f kHz", ru: "%d-бит / %.1f кГц", bits, Double(rate) / 1000.0),
                    fg: OLEDTheme.primaryText,
                    bg: OLEDTheme.cyanICE.opacity(0.14),
                    mono: true
                )
                if let kbps, kbps > 0, !isAtmos {
                    specPill(
                        AMRLocalization.format("unit.kbps", en: "%d kbps", ru: "%d кбит/с", kbps),
                        fg: OLEDTheme.primaryText.opacity(0.86),
                        bg: OLEDTheme.subtleFill,
                        mono: true
                    )
                }
                if let dr = session.playerStatus.spectralAnalysis?.ttDrScore {
                    specPill("DR\(dr)", fg: OLEDTheme.emerald, bg: OLEDTheme.emerald.opacity(0.13), mono: true)
                }
                if let dsp = session.dspSettings, dsp.mode != "passthrough" {
                    let target: String = {
                        if dsp.mode == "sdm_dop" {
                            let mult = effectiveDsdMult
                            let modeSuffix = isTrueNativeDsd ? " Native" : (isSdmLink ? " DoP" : "")
                            let activeB = session.playerStatus.dspTrellisBranches ?? dsp.trellisBranches
                            let cfgB = session.playerStatus.dspConfiguredTrellisBranches ?? dsp.configuredTrellisBranches
                            let gov = session.playerStatus.dspTrellisGovernorActive ?? dsp.trellisGovernorActive
                            if gov && activeB < cfgB {
                                return "→ DSD\(mult)\(modeSuffix) • \(activeB)/\(cfgB)"
                            }
                            if activeB > 1 {
                                return "→ DSD\(mult)\(modeSuffix) • \(activeB)b"
                            }
                            return "→ DSD\(mult)\(modeSuffix)"
                        }
                        let srcR = max(44_100, rate)
                        let outR = dsp.outputSampleRate > 0 ? dsp.outputSampleRate : 705_600
                        let factor = max(1, Int((Double(outR) / Double(srcR)).rounded()))
                        return "→ \(factor)× NOS"
                    }()
                    specPill(target, fg: OLEDTheme.violetDSP, bg: OLEDTheme.brandPurple.opacity(0.18), mono: true)
                }
            }

            if let track = session.playerStatus.track {
                Text(verbatim: "\(track.name) — \(track.artist)")
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .lineLimit(1)
            }
        }
    }

    private var engineAndPlaybackControlsCard: some View {
        let dsp = session.dspSettings
        let dspMode = (dsp?.mode ?? session.playerStatus.dspMode ?? "passthrough").lowercased()
        let isBlockedNet = dsp?.isBlockedNetworkDevice ?? ((session.playerStatus.isDlnaActive == true) && !isNetworkDspOutput)
        let isEngineActive = (dspMode == "sdm_dop" || dspMode == "hq_nos_pcm")
            && (dsp?.isRunning ?? true)
            && !isBlockedNet
        let hog = dsp?.isHogMode ?? session.playerStatus.dspIsHogMode ?? false
        let intMode = dsp?.isIntegerMode ?? session.playerStatus.dspIsIntegerMode ?? false
        let cpu = dsp?.cpuLoadPercent ?? session.playerStatus.dspCpuLoadPercent ?? 0.0
        let buf = dsp?.ringBufferFillPercent ?? session.playerStatus.dspRingBufferFillPercent ?? 0.0
        let engineTitle: String = {
            if isEngineActive, let activeName = dsp?.activePresetName, !activeName.isEmpty {
                return activeName
            }
            return AMRLocalization.string("signal.engine.default_title", en: "AMR CoreAudio Engine", ru: "Движок AMR CoreAudio")
        }()

        let kernelLabel: String = {
            let backend = dsp?.oversamplerBackend ?? "accelerateAMX"
            if backend == "metalOverlapSave" { return "Sinc-M 262k FP64" }
            return "AMX 64k FP64"
        }()

        let engineDetailLine: String? = {
            guard isEngineActive, let dsp else { return nil }
            if dspMode == "sdm_dop" {
                let order = session.playerStatus.dspTrellisOrder ?? dsp.activeTrellisOrder
                let branches = session.playerStatus.dspTrellisBranches ?? dsp.trellisBranches
                let cfgBranches = session.playerStatus.dspConfiguredTrellisBranches ?? dsp.configuredTrellisBranches
                let govActive = session.playerStatus.dspTrellisGovernorActive ?? dsp.trellisGovernorActive
                let branchText: String = govActive && branches < cfgBranches
                    ? AMRLocalization.plural(
                        cfgBranches,
                        enOne: "\(branches) of \(cfgBranches) branch (Auto)",
                        enOther: "\(branches) of \(cfgBranches) branches (Auto)",
                        ruOne: "\(branches) из \(cfgBranches) ветви (Авто)",
                        ruFew: "\(branches) из \(cfgBranches) ветвей (Авто)",
                        ruMany: "\(branches) из \(cfgBranches) ветвей (Авто)"
                    )
                    : AMRLocalization.branchesCount(branches)
                let tracebackSuffix = order > 1 ? ", L=\(dsp.trellisTracebackDepth)" : ""
                return "\(kernelLabel) • Trellis M=\(order) • \(branchText)\(tracebackSuffix)"
            }
            if dspMode == "hq_nos_pcm" {
                let shaper: String = {
                    switch dsp.nosDitherMode.lowercased() {
                    case "tpdf":
                        return AMRLocalization.string("dsp.dither.tpdf", en: "Linear TPDF Dither", ru: "Линейный дизеринг TPDF")
                    case "ns9_r2r20":
                        return "Gerzon-Craven NS9 (-38 dB)"
                    default:
                        return "Gerzon-Craven LNS15 (-48 dB)"
                    }
                }()
                let bitsTag = dsp.nosTargetBits <= 20
                    ? "20-bit R2R"
                    : AMRLocalization.format("unit.bit_depth", en: "%d-bit", ru: "%d-бит", dsp.nosTargetBits)
                let zoh = dsp.zohCompensation ? " • ZOH sinc⁻¹" : ""
                return "\(kernelLabel) • \(shaper) • \(bitsTag)\(zoh)"
            }
            return nil
        }()

        let sdmAlsaTelemetryLine: String? = {
            guard isEngineActive, isSdmLink, let dsp else { return nil }
            guard dsp.sdmLinkBufferPermille > 0 || dsp.sdmLinkXrunCount > 0 || dsp.sdmLinkRetransmitCount > 0 else {
                return nil
            }
            let alsaPct = Double(dsp.sdmLinkBufferPermille) / 10.0
            if sdmModeLabel == "TCP" && dsp.sdmLinkRetransmitCount == 0 {
                return AMRLocalization.format(
                    "signal.sdmlink.alsa_telemetry_tcp",
                    en: "Direct ALSA DMA • Buffer %.1f%% • XRUN %d",
                    ru: "Прямой ALSA DMA • Буфер %.1f%% • XRUN %d",
                    alsaPct,
                    dsp.sdmLinkXrunCount
                )
            }
            return AMRLocalization.format(
                "signal.sdmlink.alsa_telemetry",
                en: "Direct ALSA DMA • Buffer %.1f%% • XRUN %d • ARQ %d",
                ru: "Прямой ALSA DMA • Буфер %.1f%% • XRUN %d • ARQ %d",
                alsaPct,
                dsp.sdmLinkXrunCount,
                dsp.sdmLinkRetransmitCount
            )
        }()

        return signalNodeCard(
            badge: AMRLocalization.string("signal.node.engine", en: "AUDIO ENGINE", ru: "АУДИОДВИЖОК"),
            formatTag: isBitPerfect ? "0.0 dB FS" : AMRLocalization.string("signal.dsp_active", en: "DSP Active", ru: "DSP Активен"),
            formatColor: isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE,
            dotColor: isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE,
            title: engineTitle
        ) {
            if isEngineActive {
                VStack(alignment: .leading, spacing: 4) {
                    if isSdmLink {
                        let sdmLine: String = {
                            if dspMode == "sdm_dop" {
                                if isTrueNativeDsd {
                                    let rawHz = dsp?.outputSampleRate ?? session.playerStatus.dspOutputSampleRate ?? 0
                                    let effectiveHz = rawHz >= 2_822_400 ? rawHz : ((dsp?.dsdRate ?? 256) * 44_100)
                                    let mhz = Double(effectiveHz) / 1_000_000.0
                                    return AMRLocalization.format(
                                        "signal.sdmlink.engine_native_dsd",
                                        en: "SDM-Link %@ Native DSD (%@ • 1-bit / %.2f MHz) • CPU %.1f%%",
                                        ru: "SDM-Link %@ Native DSD (%@ • 1-бит / %.2f МГц) • CPU %.1f%%",
                                        sdmModeLabel,
                                        sdmWireLabel,
                                        mhz,
                                        cpu
                                    )
                                } else {
                                    let carrierHz: Int = {
                                        if let c = dsp?.dopCarrierRate, c > 0 { return c }
                                        if let p = session.playerStatus.dspDoPCarrierRate, p > 0 { return p }
                                        return 705_600
                                    }()
                                    return AMRLocalization.format(
                                        "signal.sdmlink.engine_dop_dsd",
                                        en: "SDM-Link %@ DoP DSD (%@ / %.1f kHz) • CPU %.1f%%",
                                        ru: "SDM-Link %@ DoP DSD (%@ / %.1f кГц) • CPU %.1f%%",
                                        sdmModeLabel,
                                        sdmWireLabel,
                                        Double(carrierHz) / 1000.0,
                                        cpu
                                    )
                                }
                            } else {
                                let nosHz: Int = {
                                    if let o = dsp?.outputSampleRate, o > 0 { return o }
                                    if let p = session.playerStatus.dspOutputSampleRate, p > 0 { return p }
                                    return 705_600
                                }()
                                return AMRLocalization.format(
                                    "signal.sdmlink.engine_nos",
                                    en: "SDM-Link %@ HQ NOS PCM (%@ / %.1f kHz) • CPU %.1f%%",
                                    ru: "SDM-Link %@ HQ NOS PCM (%@ / %.1f кГц) • CPU %.1f%%",
                                    sdmModeLabel,
                                    sdmWireLabel,
                                    Double(nosHz) / 1000.0,
                                    cpu
                                )
                            }
                        }()
                        Text(verbatim: sdmLine)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(OLEDTheme.violetDSP)
                            .fixedSize(horizontal: false, vertical: true)

                        if let sdmAlsaTelemetryLine {
                            Text(verbatim: sdmAlsaTelemetryLine)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(OLEDTheme.cyanICE)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else if isNetworkDspOutput {
                        let container = (session.playerStatus.upnpDsdContainer ?? dsp?.upnpDsdContainer ?? "dff").lowercased()
                        let rawHz = dsp?.outputSampleRate ?? session.playerStatus.dspOutputSampleRate ?? 0
                        let effectiveDsdHz = rawHz >= 2_822_400 ? rawHz : ((dsp?.dsdRate ?? 256) * 44_100)
                        let mhz = Double(effectiveDsdHz) / 1_000_000.0
                        let nosKhz = Double((rawHz > 0 ? rawHz : 768_000)) / 1000.0
                        let upnpLine = dspMode == "sdm_dop"
                            ? AMRLocalization.format(
                                "signal.upnp.engine_native_dsd",
                                en: "UPnP Native DSD (.%@ • 1-bit / %.2f MHz) • CPU %.1f%%",
                                ru: "UPnP Native DSD (.%@ • 1-бит / %.2f МГц) • CPU %.1f%%",
                                container,
                                mhz,
                                cpu
                            )
                            : AMRLocalization.format(
                                "signal.upnp.engine_nos",
                                en: "UPnP HQ NOS PCM (24-bit WAV / %.1f kHz) • CPU %.1f%%",
                                ru: "UPnP HQ NOS PCM (24-бит WAV / %.1f кГц) • CPU %.1f%%",
                                nosKhz,
                                cpu
                            )
                        Text(verbatim: upnpLine)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(OLEDTheme.violetDSP)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(
                            String(
                                format: "%@ • %@ • CPU %.1f%% • %@ %d%%",
                                hog
                                    ? AMRLocalization.string("signal.hog_mode", en: "Hog Mode", ru: "Монопольный (Hog)")
                                    : AMRLocalization.string("signal.shared_mode", en: "Shared Mode", ru: "Общий режим"),
                                intMode ? "Integer" : "Float",
                                cpu,
                                AMRLocalization.string("signal.buffer", en: "Buffer", ru: "Буфер"),
                                Int(buf.rounded())
                            )
                        )
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(OLEDTheme.cyanICE)
                    }

                    if let engineDetailLine {
                        Text(verbatim: engineDetailLine)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(OLEDTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((isNetworkDspOutput ? OLEDTheme.violetDSP : OLEDTheme.cyanICE).opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

                Divider().background(OLEDTheme.hairlineBorder).padding(.vertical, 4)
            }

            Button {
                HapticsManager.selection()
                withAnimation(.easeInOut(duration: 0.18)) {
                    selectedTab = .dsp
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(OLEDTheme.violetDSP)
                    Text(
                        AMRLocalization.format(
                            "signal.open_dsp_tab",
                            en: "DSP, A/B & Room Auto-PEQ (%@)",
                            ru: "DSP, A/B и Room Auto-PEQ (%@)",
                            session.dspSettings?.activePresetName ?? "Bit-Perfect"
                        )
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OLEDTheme.primaryText)
                    .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(OLEDTheme.tertiaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(OLEDTheme.violetDSP.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(OLEDTheme.violetDSP.opacity(0.28), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var outputDACNodeCard: some View {
        let defaultOutLabel = AMRLocalization.string("signal.system_output", en: "System Output", ru: "Системный выход")
        let rawDacName = session.playerStatus.audioDeviceName ?? session.audioDevices?.currentDevice?.name ?? defaultOutLabel
        let overrideName = session.signalPathTopology.dacNameOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        let dacTitle = overrideName.isEmpty ? rawDacName : overrideName
        let dacConnLabel = session.signalPathTopology.dacConnectionLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let isDLNA = session.playerStatus.isDlnaActive ?? session.dspSettings?.isDlnaActive ?? isSdmLink
        let isBluOS = session.audioDevices?.currentDevice?.transportProtocol?.lowercased() == "bluos"
            || rawDacName.localizedCaseInsensitiveContains("Bluesound")
        let currentDevRate: Double? = {
            guard let dev = session.audioDevices?.currentDevice else { return nil }
            if !isDLNA && dev.isDLNA { return nil }
            if dev.isDLNA, let cur = dev.currentSampleRate, let maxR = dev.maxSampleRate, abs(cur - maxR) < 1.0 {
                return nil
            }
            return dev.currentSampleRate
        }()
        let rateHz = Int(session.playerStatus.audioDeviceSampleRate ?? currentDevRate ?? Double(session.playerStatus.sourceSampleRate ?? 48000))
        let outBits = session.playerStatus.audioDeviceBitDepth ?? session.playerStatus.sourceBitDepth ?? 24
        let dsdRate = effectiveDsdMult
        let dspMode = (session.dspSettings?.mode ?? session.playerStatus.dspMode ?? "passthrough").lowercased()
        let isBlockedNet = session.dspSettings?.isBlockedNetworkDevice ?? (isDLNA && !isNetworkDspOutput)
        let isEngineActive = (dspMode == "sdm_dop" || dspMode == "hq_nos_pcm")
            && (session.dspSettings?.isRunning ?? true)
            && !isBlockedNet

        let isBuiltInMacAudio: Bool = !isDLNA
            && !isSdmLink
            && overrideName.isEmpty
            && (session.audioDevices?.currentDevice?.transportType?.lowercased() == "builtin"
                || session.dspSettings?.activeOutputTransport.lowercased() == "builtin")

        let nodeBadge: String = {
            if isSdmLink {
                return "SDM-LINK \(sdmModeLabel)"
            }
            if isTrueNativeDsd {
                return AMRLocalization.string("signal.node.net_dsd", en: "NETWORK DSD ENDPOINT", ru: "СЕТЕВОЙ DSD ЭНДПОИНТ")
            }
            if isDLNA {
                return isBluOS
                    ? AMRLocalization.string("signal.node.net_streamer", en: "NETWORK STREAMER", ru: "СЕТЕВОЙ СТРИМЕР")
                    : AMRLocalization.string("signal.node.net_dac", en: "NETWORK DAC", ru: "СЕТЕВОЙ ЦАП")
            }
            if isBuiltInMacAudio {
                return AMRLocalization.string("signal.node.builtin_mac", en: "BUILT-IN MAC AUDIO", ru: "ВСТРОЕННЫЙ АУДИОВЫХОД")
            }
            return AMRLocalization.string("signal.node.dac", en: "OUTPUT DAC", ru: "ВЫХОДНОЙ ЦАП")
        }()

        let nodeFormatTag: String = {
            if isNetworkDspOutput {
                if dspMode == "sdm_dop" && isEngineActive {
                    return isTrueNativeDsd ? "Native DSD\(dsdRate)" : "DoP DSD\(dsdRate)"
                }
                if dspMode == "hq_nos_pcm" && isEngineActive {
                    let nosHz = session.dspSettings?.outputSampleRate ?? session.playerStatus.dspOutputSampleRate ?? 705_600
                    let effHz = nosHz > 0 ? nosHz : 705_600
                    return AMRLocalization.format("unit.khz", en: "%.1f kHz", ru: "%.1f кГц", Double(effHz) / 1000.0)
                }
                let srcHz = session.playerStatus.sourceSampleRate ?? rateHz
                return AMRLocalization.format("unit.khz", en: "%.1f kHz", ru: "%.1f кГц", Double(srcHz) / 1000.0)
            }
            if isDLNA {
                return "DLNA / UPnP"
            }
            return AMRLocalization.format("unit.khz", en: "%.1f kHz", ru: "%.1f кГц", Double(rateHz) / 1000.0)
        }()

        let dacTransportDetail: String? = {
            if isSdmLink {
                if isEngineActive && dspMode == "sdm_dop" {
                    if isTrueNativeDsd {
                        let rawHz = session.dspSettings?.outputSampleRate ?? session.playerStatus.dspOutputSampleRate ?? 0
                        let effHz = rawHz >= 2_822_400 ? rawHz : (dsdRate * dsdGridBaseHz)
                        return AMRLocalization.format(
                            "signal.sdmlink.dac_native_dsd",
                            en: "SDM-Link %@ Native DSD (%@ • 1-bit / %.2f MHz) • Direct ALSA DMA",
                            ru: "SDM-Link %@ Native DSD (%@ • 1-бит / %.2f МГц) • Прямой ALSA DMA",
                            sdmModeLabel,
                            sdmWireLabel,
                            Double(effHz) / 1_000_000.0
                        )
                    } else {
                        let carrierHz = session.dspSettings?.dopCarrierRate ?? session.playerStatus.dspDoPCarrierRate ?? 705_600
                        return AMRLocalization.format(
                            "signal.sdmlink.dac_dop_dsd",
                            en: "SDM-Link %@ DoP DSD (%@ / %.1f kHz) • Direct ALSA DMA",
                            ru: "SDM-Link %@ DoP DSD (%@ / %.1f кГц) • Прямой ALSA DMA",
                            sdmModeLabel,
                            sdmWireLabel,
                            Double(carrierHz > 0 ? carrierHz : 705_600) / 1000.0
                        )
                    }
                }
                if isEngineActive && dspMode == "hq_nos_pcm" {
                    let nosHz = session.dspSettings?.outputSampleRate ?? session.playerStatus.dspOutputSampleRate ?? 705_600
                    return AMRLocalization.format(
                        "signal.sdmlink.dac_nos",
                        en: "SDM-Link %@ HQ NOS PCM (%@ / %.1f kHz) • Direct ALSA DMA",
                        ru: "SDM-Link %@ HQ NOS PCM (%@ / %.1f кГц) • Прямой ALSA DMA",
                        sdmModeLabel,
                        sdmWireLabel,
                        Double(nosHz > 0 ? nosHz : 705_600) / 1000.0
                    )
                }
                let srcHz = session.playerStatus.sourceSampleRate ?? rateHz
                return AMRLocalization.format(
                    "signal.sdmlink.dac_pcm",
                    en: "SDM-Link %@ Bit-Perfect PCM • %d-bit / %.1f kHz • Direct ALSA DMA",
                    ru: "SDM-Link %@ Bit-Perfect PCM • %d-бит / %.1f кГц • Прямой ALSA DMA",
                    sdmModeLabel,
                    outBits,
                    Double(srcHz) / 1000.0
                )
            }
            if isNetworkDspOutput && isEngineActive {
                let container = (session.playerStatus.upnpDsdContainer ?? session.dspSettings?.upnpDsdContainer ?? "dff").lowercased()
                if dspMode == "sdm_dop" {
                    let rawHz = session.dspSettings?.outputSampleRate ?? session.playerStatus.dspOutputSampleRate ?? 0
                    let effHz = rawHz >= 2_822_400 ? rawHz : (dsdRate * dsdGridBaseHz)
                    return AMRLocalization.format(
                        "signal.upnp.dac_native_dsd",
                        en: "UPnP Native DSD (.%@ • 1-bit / %.2f MHz) • AMR NAA / MPD",
                        ru: "UPnP Native DSD (.%@ • 1-бит / %.2f МГц) • AMR NAA / MPD",
                        container,
                        Double(effHz) / 1_000_000.0
                    )
                }
                let nosHz = session.dspSettings?.outputSampleRate ?? session.playerStatus.dspOutputSampleRate ?? 768_000
                return AMRLocalization.format(
                    "signal.upnp.dac_nos",
                    en: "UPnP HQ NOS PCM (24-bit WAV / %.1f kHz) • AMR NAA / MPD",
                    ru: "UPnP HQ NOS PCM (24-бит WAV / %.1f кГц) • AMR NAA / MPD",
                    Double(nosHz > 0 ? nosHz : 768_000) / 1000.0
                )
            }
            return nil
        }()

        let dacMetaLine: String? = {
            var parts: [String] = []
            if !dacConnLabel.isEmpty {
                parts.append(AMRLocalization.format("signal.dac_input", en: "Input: %@", ru: "Вход: %@", dacConnLabel))
            }
            if let dacTransportDetail {
                parts.append(dacTransportDetail)
            }
            if !overrideName.isEmpty && overrideName != rawDacName {
                parts.append("CoreAudio: \(rawDacName)")
            }
            return parts.isEmpty ? nil : parts.joined(separator: " • ")
        }()

        return signalNodeCard(
            badge: nodeBadge,
            formatTag: nodeFormatTag,
            formatColor: (isNetworkDspOutput || isSdmLink) ? OLEDTheme.violetDSP : OLEDTheme.cyanICE,
            dotColor: OLEDTheme.emerald,
            title: dacTitle
        ) {
            if let dacMetaLine {
                Text(dacMetaLine)
                    .font(.caption2)
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let devices = session.audioDevices?.devices, !devices.isEmpty, canSelectDAC {
                let activeUid = session.audioDevices?.currentDevice?.uid
                let deviceNodes: [AMRStableMenuNode] = devices.map { dev in
                    let isSelected = (activeUid != nil) ? (activeUid == dev.uid) : dev.isDefault
                    let subtitle = dev.localizedCapabilitySubtitle
                    return .item(
                        id: dev.uid,
                        title: dev.localizedPickerDisplayTitle,
                        subtitle: subtitle.isEmpty ? nil : subtitle,
                        isSelected: isSelected
                    )
                }
                AMRStableNativeMenuButton(
                    nodes: deviceNodes,
                    accessibilityLabel: AMRLocalization.string("signal.switch_dac", en: "Switch Output Device", ru: "Сменить устройство вывода"),
                    onSelect: { chosenUid in
                        if let dev = devices.first(where: { $0.uid == chosenUid }) {
                            Task { await session.selectAudioDevice(dev) }
                        }
                    }
                ) {
                    HStack {
                        Image(systemName: "hifispeaker.2")
                            .font(.caption)
                        Text(AMRLocalization.string("signal.switch_dac", en: "Switch Output Device", ru: "Сменить устройство вывода"))
                            .font(.caption.weight(.semibold))
                            .singleLineNoWrap()
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                    .foregroundStyle(OLEDTheme.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(OLEDTheme.borderBright, lineWidth: 1)
                    )
                }
            } else if dacMetaLine == nil {
                Text(AMRLocalization.string("signal.coreaudio_direct", en: "Direct macOS CoreAudio connection", ru: "Прямое подключение macOS CoreAudio"))
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.secondaryText)
            }

            if isDLNA && canSelectDAC {
                Button {
                    HapticsManager.selection()
                    Task { await session.deselectDLNARenderer() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                            .font(.caption)
                        Text(AMRLocalization.string("signal.dlna_return_mac", en: "Disconnect DLNA → Local Mac DAC", ru: "Отключить DLNA → Локальный ЦАП Mac"))
                            .font(.caption.weight(.semibold))
                            .singleLineNoWrap()
                        Spacer()
                    }
                    .foregroundStyle(OLEDTheme.amberWarn)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(OLEDTheme.amberWarn.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(OLEDTheme.amberWarn.opacity(0.35), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func amplifierNodeCard(name: String) -> some View {
        let connected = session.playerStatus.ampConnected == true
        let warming = session.playerStatus.isAmpWarmingUp
        let poweredOn = session.playerStatus.ampPoweredOn != false
        let attempt = session.playerStatus.ampReconnectAttempt ?? 0
        let retrySec = session.playerStatus.ampNextRetrySec
        let remSec = max(0, session.playerStatus.ampWarmupRemainingSec ?? session.playerStatus.ampPowerOnDelaySec ?? 5)
        let endpoint = session.playerStatus.ampEndpoint ?? ""
        let offlineReason = session.playerStatus.localizedAmpOfflineReason
        let ampRoleBadge = session.signalPathTopology.ampRole.badgeLabel
        let ampConnLabel = session.signalPathTopology.ampConnectionLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBrand = (session.playerStatus.ampBrandName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let statusPillText: String = {
            if !connected {
                if session.isAmpManualReconnectPending {
                    return AMRLocalization.string("amp.badge.connecting", en: "CONNECTING…", ru: "ПОДКЛЮЧЕНИЕ…")
                }
                if session.playerStatus.ampReconnecting == true && attempt >= 1 {
                    return AMRLocalization.format("amp.badge.retry", en: "RETRY #%d", ru: "ПОПЫТКА #%d", attempt)
                }
                if session.playerStatus.ampReconnecting == true {
                    return AMRLocalization.string("amp.badge.connecting", en: "CONNECTING…", ru: "ПОДКЛЮЧЕНИЕ…")
                }
                if attempt >= 1 {
                    return AMRLocalization.format("amp.badge.retry", en: "RETRY #%d", ru: "ПОПЫТКА #%d", attempt)
                }
                return AMRLocalization.string("amp.badge.offline", en: "OFFLINE", ru: "НЕТ СВЯЗИ")
            }
            if warming {
                return AMRLocalization.format("amp.badge.warmup", en: "WARM-UP %ds", ru: "ПРОГРЕВ %d с", remSec)
            }
            if !poweredOn {
                return AMRLocalization.string("amp.badge.standby", en: "STANDBY", ru: "ОЖИДАНИЕ")
            }
            return AMRLocalization.string("amp.badge.online", en: "ONLINE", ru: "ОНЛАЙН")
        }()

        let statusTint: Color = {
            if !connected { return OLEDTheme.crimsonLive }
            if warming || !poweredOn { return OLEDTheme.amberWarn }
            return OLEDTheme.emerald
        }()

        let showVolumeBadge = connected && poweredOn
        let inputPrefix = ampConnLabel.isEmpty
            ? ""
            : AMRLocalization.format("signal.amp_input_prefix", en: "Input: %@ • ", ru: "Вход: %@ • ", ampConnLabel)
        let protocolBrandSuffix = (!rawBrand.isEmpty && name.caseInsensitiveCompare(rawBrand) != .orderedSame)
            ? " (\(rawBrand))"
            : ""

        return signalNodeCard(
            badge: ampRoleBadge,
            formatTag: showVolumeBadge ? "\(session.playerStatus.effectiveVolume)%" : statusPillText,
            formatColor: showVolumeBadge
                ? ((session.playerStatus.ampMuted ?? false) ? OLEDTheme.amberWarn : OLEDTheme.emerald)
                : statusTint,
            dotColor: statusTint,
            title: name
        ) {
            WrappingPillsLayout(spacing: 6) {
                specPill(statusPillText, fg: statusTint, bg: statusTint.opacity(0.14), mono: true)
                specPill(
                    AMRLocalization.format("signal.amp_limit_pill", en: "Max %d%%", ru: "Лимит %d%%", session.playerStatus.effectiveMaxVolume),
                    fg: OLEDTheme.primaryText,
                    bg: OLEDTheme.subtleFill,
                    mono: true
                )
                if session.playerStatus.ampSoundCheckEnabled == true {
                    let scText: String = {
                        if let scDb = session.playerStatus.ampSoundCheckGainDb {
                            var base = String(format: "SoundCheck %+.1f dB", scDb)
                            if let offset = session.playerStatus.ampSoundCheckOffset,
                               let baseVol = session.playerStatus.ampBaseVolume {
                                let sign = offset >= 0 ? "+" : ""
                                let baseWord = AMRLocalization.string("signal.amp_base_vol", en: "base", ru: "база")
                                base += " (\(sign)\(offset)%, \(baseWord) \(baseVol)%)"
                            }
                            return base
                        }
                        return "SoundCheck iTunNORM"
                    }()
                    specPill(
                        scText,
                        fg: OLEDTheme.cyanICE,
                        bg: OLEDTheme.cyanICE.opacity(0.14),
                        mono: true
                    )
                }
                if session.playerStatus.ampMuted == true && showVolumeBadge {
                    specPill(
                        AMRLocalization.string("volume.muted_short", en: "MUTE", ru: "БЕЗ ЗВУКА"),
                        fg: OLEDTheme.amberWarn,
                        bg: OLEDTheme.amberWarn.opacity(0.14),
                        mono: true
                    )
                }
            }

            HStack(spacing: 8) {
                if !connected {
                    Button {
                        HapticsManager.tap()
                        Task { await session.reconnectAmp() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.trianglehead.2.clockwise")
                                .font(.caption2.weight(.bold))
                            Text(AMRLocalization.string("amp.reconnect_btn", en: "Reconnect", ru: "Переподключить"))
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(OLEDTheme.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(OLEDTheme.crimsonLive.opacity(0.18), in: Capsule())
                        .overlay(Capsule().stroke(OLEDTheme.crimsonLive.opacity(0.4), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isAmpManualReconnectPending)
                }

                if connected {
                    Button {
                        HapticsManager.transportAction()
                        Task { await session.toggleAmpPower() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "power")
                                .font(.caption2.weight(.bold))
                            Text(
                                poweredOn
                                    ? AMRLocalization.string("amp.standby_btn", en: "Standby", ru: "В Standby")
                                    : AMRLocalization.string("amp.power_on_btn", en: "Power On", ru: "Включить")
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(poweredOn ? OLEDTheme.emerald : OLEDTheme.amberWarn)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background((poweredOn ? OLEDTheme.emerald : OLEDTheme.amberWarn).opacity(0.14), in: Capsule())
                        .overlay(Capsule().stroke((poweredOn ? OLEDTheme.emerald : OLEDTheme.amberWarn).opacity(0.38), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 2)

            if !endpoint.isEmpty || (!connected && offlineReason != nil) {
                VStack(alignment: .leading, spacing: 2) {
                    if !endpoint.isEmpty {
                        let suffix = (!connected && (retrySec ?? 0) > 0)
                            ? AMRLocalization.format("amp.retry_in", en: " • Retry in %ds", ru: " • Повтор через %d с", retrySec!)
                            : ""
                        Text(verbatim: "\(inputPrefix)TCP\(protocolBrandSuffix) \(endpoint)\(suffix)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(OLEDTheme.tertiaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if !inputPrefix.isEmpty {
                        Text(verbatim: String(inputPrefix.dropLast(3)))
                            .font(.caption2)
                            .foregroundStyle(OLEDTheme.secondaryText)
                    }
                    if !connected, let offlineReason {
                        Text(offlineReason)
                            .font(.caption2)
                            .foregroundStyle(OLEDTheme.crimsonLive)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                let tcpSummary = AMRLocalization.format(
                    "signal.amp_tcp_limit",
                    en: "Hardware TCP volume control • Limit up to %d%%",
                    ru: "Аппаратная громкость по TCP • Лимит до %d%%",
                    session.playerStatus.effectiveMaxVolume
                )
                Text(verbatim: "\(inputPrefix)\(tcpSummary)\(protocolBrandSuffix)")
                    .font(.caption)
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Room Auto-PEQ 64-Bit Card (with Instant A/B Compare)

    @ViewBuilder
    private var roomAutoPEQCard: some View {
        let room = session.roomAcousticState ?? RoomAcousticState()
        let roomProfA = room.profiles.first(where: { $0.id == roomSlotAProfileId }) ?? room.profiles.first
        let roomProfB = room.profiles.first(where: { $0.id == roomSlotBProfileId }) ?? (room.profiles.count > 1 ? room.profiles[1] : nil)
        let canToggleRoom = canSelectDSP || canMeasureRoom

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AMRLocalization.string("signal.room_peq.header", en: "ROOM FR • AUTO-PEQ 64-BIT", ru: "АЧХ КОМНАТЫ • AUTO-PEQ 64-BIT"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .singleLineNoWrap()
                Spacer()
                if calibrator.isExternalUSBMic && calibrator.isRunning {
                    specPill(
                        AMRLocalization.string("room.usb_mic", en: "USB MIC", ru: "USB-МИКРОФОН"),
                        fg: OLEDTheme.cyanICE,
                        bg: OLEDTheme.cyanICE.opacity(0.16),
                        mono: true
                    )
                }
                Text(
                    room.enabled
                        ? AMRLocalization.string("common.on.upper", en: "ON", ru: "ВКЛ")
                        : AMRLocalization.string("common.off.upper", en: "OFF", ru: "ВЫКЛ")
                )
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(room.enabled ? OLEDTheme.emerald : OLEDTheme.cyanICE)
                .singleLineNoWrap(fixedHorizontal: true)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background((room.enabled ? OLEDTheme.emerald : OLEDTheme.cyanICE).opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            }

            HStack(spacing: 8) {
                Button {
                    HapticsManager.selection()
                    Task { await session.toggleRoomCorrection(!room.enabled) }
                } label: {
                    Text(
                        room.enabled
                            ? AMRLocalization.string("common.on", en: "On", ru: "Вкл")
                            : AMRLocalization.string("common.off", en: "Off", ru: "Выкл")
                    )
                    .font(.caption.weight(.bold))
                    .singleLineNoWrap(fixedHorizontal: true)
                    .foregroundStyle(room.enabled ? Color.black : OLEDTheme.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(room.enabled ? OLEDTheme.emerald : OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                }
                .disabled(!(canSelectDSP || canMeasureRoom))
                .opacity((canSelectDSP || canMeasureRoom) ? 1.0 : 0.55)

                if !room.profiles.isEmpty {
                    let profileNodes: [AMRStableMenuNode] = room.profiles.map { prof in
                        .item(id: prof.id, title: prof.name, isSelected: prof.id == room.activeProfileId)
                    }
                    AMRStableNativeMenuButton(
                        nodes: profileNodes,
                        isDisabled: !(canSelectDSP || canMeasureRoom),
                        onSelect: { chosenId in
                            Task { await session.selectRoomProfile(id: chosenId) }
                        }
                    ) {
                        selectorLabel(
                            text: room.activeProfile?.name
                                ?? AMRLocalization.string("room.default_profile_name", en: "Room Profile", ru: "Профиль комнаты")
                        )
                    }

                    if canMeasureRoom, let activeProf = room.activeProfile {
                        let actionNodes: [AMRStableMenuNode] = [
                            .item(
                                id: "rename",
                                title: AMRLocalization.string("common.rename", en: "Rename Profile", ru: "Переименовать"),
                                systemImage: "pencil"
                            ),
                            .item(
                                id: "delete",
                                title: AMRLocalization.string("room.delete_profile", en: "Delete Profile", ru: "Удалить профиль"),
                                systemImage: "trash",
                                isDestructive: true
                            )
                        ]
                        AMRStableNativeMenuButton(
                            nodes: actionNodes,
                            onSelect: { actionId in
                                if actionId == "rename" {
                                    renameProfileDraft = activeProf.name
                                    showRenameProfileAlert = true
                                } else if actionId == "delete" {
                                    showDeleteProfileConfirm = true
                                }
                            }
                        ) {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(OLEDTheme.secondaryText)
                                .frame(width: 32, height: 32)
                                .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }

            if !room.profiles.isEmpty {
                Button {
                    HapticsManager.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        showRoomABCompare.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(OLEDTheme.emerald)
                        Text(AMRLocalization.string("room.ab.toggle", en: "Compare PEQ A / B / Flat", ru: "Сравнить PEQ A / B / Байпас"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(OLEDTheme.secondaryText)
                        Spacer()
                        Image(systemName: showRoomABCompare ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showRoomABCompare {
                    HStack(spacing: 6) {
                        abCompareButton(
                            badge: "PEQ A",
                            subtitle: roomProfA?.name ?? "—",
                            isActive: room.enabled && room.activeProfile?.id == roomProfA?.id,
                            tint: OLEDTheme.emerald
                        ) {
                            if let prof = roomProfA {
                                HapticsManager.transportAction()
                                Task {
                                    if room.activeProfile?.id != prof.id {
                                        await session.selectRoomProfile(id: prof.id)
                                    }
                                    if !room.enabled {
                                        await session.toggleRoomCorrection(true)
                                    }
                                }
                            }
                        }
                        .disabled(!canToggleRoom || roomProfA == nil)

                        if let roomProfB, roomProfB.id != roomProfA?.id {
                            abCompareButton(
                                badge: "PEQ B",
                                subtitle: roomProfB.name,
                                isActive: room.enabled && room.activeProfile?.id == roomProfB.id,
                                tint: OLEDTheme.cyanICE
                            ) {
                                HapticsManager.transportAction()
                                Task {
                                    if room.activeProfile?.id != roomProfB.id {
                                        await session.selectRoomProfile(id: roomProfB.id)
                                    }
                                    if !room.enabled {
                                        await session.toggleRoomCorrection(true)
                                    }
                                }
                            }
                            .disabled(!canToggleRoom)
                        }

                        abCompareButton(
                            badge: "FLAT",
                            subtitle: AMRLocalization.string("dsp.ab.bypass", en: "Bypass", ru: "Байпас"),
                            isActive: !room.enabled,
                            tint: OLEDTheme.amberWarn
                        ) {
                            HapticsManager.transportAction()
                            Task { await session.toggleRoomCorrection(false) }
                        }
                        .disabled(!canToggleRoom)
                    }
                }
            }

            if canMeasureRoom {
                HStack(spacing: 8) {
                    if calibrator.isRunning {
                        Button(role: .destructive) {
                            HapticsManager.tap()
                            calibrator.cancelCalibration(using: session)
                        } label: {
                            Label(
                                AMRLocalization.string("room.stop_mic", en: "Stop Sweep", ru: "Остановить замер"),
                                systemImage: "stop.circle.fill"
                            )
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(OLEDTheme.crimsonLive)
                    } else {
                        Button {
                            HapticsManager.tap()
                            calibrator.startCalibration(using: session)
                        } label: {
                            Label(
                                AMRLocalization.string("room.quick_mic", en: "Quick Mic Calibration", ru: "Быстрый замер микрофоном"),
                                systemImage: "mic.fill"
                            )
                            .font(.caption.weight(.bold))
                            .singleLineNoWrap()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(OLEDTheme.brandPink)

                        Button {
                            HapticsManager.tap()
                            showAudioFileImporter = true
                        } label: {
                            Image(systemName: "waveform.badge.plus")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(OLEDTheme.borderBright, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AMRLocalization.string("room.import_file", en: "Import Sweep Audio File", ru: "Загрузить аудиофайл замера"))
                    }
                }
            }

            switch calibrator.phase {
            case .requestingPermission:
                Text(AMRLocalization.string("room.status.perm", en: "Requesting microphone access…", ru: "Запрос доступа к микрофону…"))
                    .font(.caption2)
                    .foregroundStyle(OLEDTheme.cyanICE)
            case .warmingUp(let p):
                ProgressView(value: p)
                    .tint(OLEDTheme.amberWarn)
                Text(AMRLocalization.string("room.status.warmup", en: "Playing calibrated pink noise on Mac — settling room acoustics…", ru: "Прогрев акустики калиброванным розовым шумом на Mac…"))
                    .font(.caption2)
                    .foregroundStyle(OLEDTheme.amberWarn)
            case .averaging(let p, let rem):
                ProgressView(value: p)
                    .tint(OLEDTheme.emerald)
                Text(
                    AMRLocalization.format(
                        "room.status.averaging",
                        en: "Averaging 31-band 1/3-octave response at listening position (%.1f s)…",
                        ru: "Усреднение 31 полосы 1/3 октавы в точке прослушивания (%.1f с)…",
                        rem
                    )
                )
                .font(.caption2)
                .foregroundStyle(OLEDTheme.emerald)
            case .submitting:
                Text(AMRLocalization.string("room.status.submitting", en: "Synthesizing 64-bit minimum-phase biquad filters…", ru: "Синтез 64-битных биквад-фильтров Auto-PEQ…"))
                    .font(.caption2)
                    .foregroundStyle(OLEDTheme.cyanICE)
            case .failed(let msg):
                Text(msg)
                    .font(.caption2)
                    .foregroundStyle(OLEDTheme.crimsonLive)
            case .idle:
                EmptyView()
            }

            if let liveCurve = calibrator.liveMeasuredCurveDB {
                let previewProfile = RoomAcousticProfile(
                    id: "live-preview",
                    name: AMRLocalization.string("room.live_mic", en: "Live Mic", ru: "Замер"),
                    measuredResponseDB: liveCurve,
                    targetCurveDB: RoomAcousticDSPAnalyzer.defaultHarmanTargetCurveDB(),
                    correctedResponseDB: []
                )
                RoomEQCurvePlot(profile: previewProfile, isEnabled: false)
            } else if let prof = room.activeProfile {
                RoomEQCurvePlot(profile: prof, isEnabled: room.enabled)

                if !prof.eqBands.isEmpty {
                    WrappingPillsLayout(spacing: 5) {
                        if prof.preampGainDB < -0.05 {
                            specPill(
                                AMRLocalization.format("room.preamp_pill", en: "Preamp %.1f dB", ru: "Преамп %.1f дБ", prof.preampGainDB),
                                fg: OLEDTheme.cyanICE,
                                bg: OLEDTheme.cyanICE.opacity(0.12),
                                mono: true
                            )
                        }
                        ForEach(prof.eqBands) { band in
                            let freqLabel = band.frequencyHz >= 1000
                                ? AMRLocalization.format("unit.khz_compact", en: "%.1fk", ru: "%.1f кГц", band.frequencyHz / 1000.0)
                                : AMRLocalization.format("unit.hz_compact", en: "%dHz", ru: "%d Гц", Int(band.frequencyHz.rounded()))
                            specPill(
                                AMRLocalization.format("room.eq_band_pill", en: "%@ %+.1fdB Q%.1f", ru: "%@ %+.1f дБ Q%.1f", freqLabel, band.gainDB, band.q),
                                fg: band.gainDB < 0 ? OLEDTheme.emerald : OLEDTheme.amberWarn,
                                bg: OLEDTheme.surfaceElevated,
                                mono: true
                            )
                        }
                    }
                }
            } else {
                Text(AMRLocalization.string("room.empty_hint", en: "Hold your iPhone or iPad at ear level in your listening position and tap Quick Mic Calibration.", ru: "Держите iPhone или iPad на уровне ушей в точке прослушивания и нажмите «Быстрый замер микрофоном»."))
                    .font(.caption2)
                    .foregroundStyle(OLEDTheme.tertiaryText)
            }
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    // MARK: - Building Blocks

    private func signalNodeCard<Content: View>(
        badge: String,
        formatTag: String,
        formatColor: Color,
        dotColor: Color,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(dotColor)
                .frame(width: 9, height: 9)
                .padding(.top, 5)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(badge)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(OLEDTheme.secondaryText)
                    Spacer()
                    Text(formatTag)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(formatColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(formatColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }

                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(OLEDTheme.primaryText)

                content()
            }
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private func nodeConnector(activeColor: Color) -> some View {
        HStack {
            Rectangle()
                .fill(activeColor.opacity(0.65))
                .frame(width: 2, height: 14)
                .padding(.leading, 18)
            Spacer()
        }
    }

    private func masteringPickerRow(
        title: String,
        badge: String,
        badgeActive: Bool,
        currentId: String,
        options: [OptionModeDescriptor],
        isEnabled: Bool = true,
        onSelect: @escaping (String) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .singleLineNoWrap()
                Spacer(minLength: 8)
                Text(badge)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(badgeActive ? OLEDTheme.amberWarn : OLEDTheme.emerald)
                    .singleLineNoWrap(fixedHorizontal: true)
            }

            if !options.isEmpty {
                let optionNodes: [AMRStableMenuNode] = options.map { opt in
                    .item(id: opt.id, title: opt.title, isSelected: opt.id == currentId)
                }
                AMRStableNativeMenuButton(
                    nodes: optionNodes,
                    isDisabled: !isEnabled,
                    onSelect: onSelect
                ) {
                    let selectedTitle = options.first(where: { $0.id == currentId })?.title ?? currentId
                    selectorLabel(text: selectedTitle)
                }
                .opacity(isEnabled ? 1.0 : 0.55)
            }
        }
        .padding(.vertical, 2)
    }

    private func selectorLabel(text: String) -> some View {
        HStack {
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(OLEDTheme.primaryText)
                .lineLimit(1)
            Spacer()
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2)
                .foregroundStyle(OLEDTheme.secondaryText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(OLEDTheme.borderBright, lineWidth: 1)
        )
    }

    private func specPill(_ text: String, fg: Color, bg: Color, mono: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: mono ? .monospaced : .default))
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

public struct WrappingPillsLayout: Layout {
    public var spacing: CGFloat

    public init(spacing: CGFloat = 6) {
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : currentX, height: currentY + lineHeight)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

private struct RoomEQCurvePlot: View {
    let profile: RoomAcousticProfile
    let isEnabled: Bool

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack {
                    Path { p in
                        let w = geo.size.width
                        let h = geo.size.height
                        p.move(to: CGPoint(x: 0, y: h * 0.5))
                        p.addLine(to: CGPoint(x: w, y: h * 0.5))
                    }
                    .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)

                    curvePath(values: profile.targetCurveDB, in: geo.size)
                        .stroke(OLEDTheme.secondaryText, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))

                    curvePath(values: profile.measuredResponseDB, in: geo.size)
                        .stroke(OLEDTheme.amberWarn.opacity(0.85), lineWidth: 1.6)

                    if isEnabled && !profile.correctedResponseDB.isEmpty {
                        curvePath(values: profile.correctedResponseDB, in: geo.size)
                            .stroke(OLEDTheme.emerald, lineWidth: 2.0)
                    }
                }
            }
            .frame(height: 96)
            .padding(6)
            .background(OLEDTheme.instrumentChassis, in: RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(OLEDTheme.instrumentBorder, lineWidth: 1)
            )

            HStack(spacing: 12) {
                legendItem(color: OLEDTheme.secondaryText, text: AMRLocalization.string("signal.room_peq.target", en: "Target", ru: "Целевая"))
                legendItem(color: OLEDTheme.amberWarn, text: AMRLocalization.string("signal.room_peq.measured", en: "Mic Measurement", ru: "Замер микрофона"))
                legendItem(color: OLEDTheme.emerald, text: "Auto-PEQ")
                Spacer()
            }
            .font(.caption2)
            .foregroundStyle(OLEDTheme.secondaryText)
        }
    }

    private func legendItem(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
        }
    }

    private func curvePath(values: [Double], in size: CGSize) -> Path {
        Path { path in
            guard values.count > 1 else { return }
            let count = values.count
            for (idx, db) in values.enumerated() {
                let x = size.width * CGFloat(idx) / CGFloat(count - 1)
                let clampedDB = max(-12.0, min(12.0, db))
                let normalized = (12.0 - clampedDB) / 24.0
                let y = size.height * CGFloat(normalized)
                if idx == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
        }
    }
}

/// Custom presentation sizing so iPad displays Signal Path at PWA desktop width (`~1060pt`)
/// rather than a narrow `.form` sheet.
public struct SignalPathPresentationSizing: PresentationSizing {
    public init() {}

    public func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: 1060, height: 880)
    }
}

private struct PWASignalPathSheetModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            content.presentationSizing(SignalPathPresentationSizing())
        } else {
            content
        }
    }
}

public extension View {
    func pwaSignalPathSheetPresentation() -> some View {
        modifier(PWASignalPathSheetModifier())
    }
}

// MARK: - Isolated High-Frequency Telemetry Cards (Zero ScrollView Tree Re-Diffing)

private struct LiveRTACanvasHost: View {
    let session: AMRSessionStore
    let sampleRateHz: Int
    let isAuthenticHiRes: Bool

    var body: some View {
        SpectralRTAView(
            levels: session.rtaLevels,
            sampleRateHz: sampleRateHz,
            isAuthenticHiRes: isAuthenticHiRes,
            isPlaying: session.playerStatus.isPlaying,
            style: .instrument
        )
    }
}

private struct SignalPathSpectralVerifierSection: View {
    let session: AMRSessionStore

    var body: some View {
        let sa = session.liveSpectralAnalysis ?? session.playerStatus.spectralAnalysis
        let verdictKey = (sa?.verdict ?? "").lowercased()
        let isPendingOrDisabled = sa == nil || verdictKey == "analyzing" || verdictKey == "disabled"
        let isAuthentic = sa?.isAuthentic ?? false
        let sampleRate = sa?.sampleRate ?? session.playerStatus.sourceSampleRate ?? 44100
        let isHiResRate = sampleRate > 48000

        let badgeText: String = {
            if verdictKey == "disabled" {
                return AMRLocalization.string("signal.spectral.badge_standby", en: "STANDBY", ru: "ОЖИДАНИЕ")
            }
            if isPendingOrDisabled {
                return AMRLocalization.string("signal.spectral.badge_analyzing", en: "ANALYZING", ru: "АНАЛИЗ")
            }
            if isAuthentic {
                return isHiResRate
                    ? AMRLocalization.string("signal.spectral.badge_true", en: "TRUE HI-RES", ru: "TRUE HI-RES")
                    : "LOSSLESS"
            }
            return AMRLocalization.string("signal.spectral.badge_check", en: "CHECK", ru: "ПРОВЕРКА")
        }()
        let badgeTint: Color = {
            if isPendingOrDisabled { return OLEDTheme.cyanICE }
            return isAuthentic ? OLEDTheme.emerald : OLEDTheme.amberWarn
        }()
        let fallbackVerdictTitle: String = {
            if verdictKey == "disabled" {
                return AMRLocalization.string("signal.spectral.standby_title", en: "Spectral Verifier Standby", ru: "Ожидание аудиопотока")
            }
            return AMRLocalization.string("signal.spectral.analyzing_title", en: "Analyzing Audio Spectrum…", ru: "Анализ спектра потока…")
        }()

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AMRLocalization.string("signal.spectral.header", en: "SPECTRAL VERIFIER • vDSP FFT", ru: "СПЕКТРАЛЬНЫЙ ВЕРИФИКАТОР • vDSP FFT"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .singleLineNoWrap()
                Spacer()
                Text(badgeText)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(badgeTint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(badgeTint.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            }

            Text(verbatim: (isPendingOrDisabled ? nil : sa?.verdictTitle) ?? fallbackVerdictTitle)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(OLEDTheme.primaryText)

            LiveRTACanvasHost(
                session: session,
                sampleRateHz: sampleRate,
                isAuthenticHiRes: isAuthentic || isPendingOrDisabled
            )

            HStack(spacing: 6) {
                telemetryMetricCell(
                    label: AMRLocalization.string("signal.spectral.hf_band", en: "HF Band", ru: "Полоса ВЧ"),
                    value: (!isPendingOrDisabled ? sa : nil).map {
                        AMRLocalization.format("unit.khz", en: "%.1f kHz", ru: "%.1f кГц", $0.cutoffFrequencyHz / 1000.0)
                    } ?? "—"
                )
                telemetryMetricCell(
                    label: AMRLocalization.string("signal.spectral.ultrasonic", en: "Ultrasonic >22k", ru: "Ультразвук >22k"),
                    value: (!isPendingOrDisabled ? sa : nil).map { String(format: "%.1f dBFS", $0.ultrasonicEnergyDb) } ?? "—"
                )
                telemetryMetricCell(
                    label: AMRLocalization.string("signal.spectral.lsb", en: "LSB Depth", ru: "Разрядность LSB"),
                    value: (!isPendingOrDisabled ? sa : nil).map {
                        let base = AMRLocalization.format("unit.bit_depth", en: "%d-bit", ru: "%d-бит", $0.effectiveBitDepth)
                        let paddedSuffix = AMRLocalization.string("signal.lsb_padded", en: "Padded", ru: "Доп. нули")
                        return $0.isZeroPadded ? "\(base) (\(paddedSuffix))" : base
                    } ?? "—"
                )
            }

            if let desc = sa?.verdictDescription, !desc.isEmpty {
                Text(verbatim: desc)
                    .font(.caption2)
                    .foregroundStyle(OLEDTheme.secondaryText)
            }
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(badgeTint.opacity(0.3), lineWidth: 1)
        )
    }
}

private struct SignalPathMasteringDynamicsSection: View {
    let session: AMRSessionStore

    var body: some View {
        let sa = session.liveSpectralAnalysis ?? session.playerStatus.spectralAnalysis
        let dr = sa?.ttDrScore
        let phase = max(-1.0, min(1.0, sa?.phaseCorrelation ?? 0.72))
        let phaseReadoutColor: Color = {
            if phase < 0 { return OLEDTheme.crimsonLive }
            if phase < 0.45 { return OLEDTheme.cyanICE }
            return OLEDTheme.emerald
        }()

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AMRLocalization.string("signal.mastering.header", en: "MASTERING & DYNAMICS • EBU R128 / TT DR", ru: "МАСТЕРИНГ И ДИНАМИКА • EBU R128 / TT DR"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .singleLineNoWrap()
                Spacer()
                Text(verbatim: dr.map { "DR\($0)" } ?? "DR--")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.emerald)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(OLEDTheme.emerald.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            }

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    telemetryMetricCell(
                        label: AMRLocalization.string("signal.lufs.integrated", en: "Integrated", ru: "Интегральная"),
                        value: sa?.integratedLufs.map { String(format: "%.1f LUFS", $0) } ?? "—"
                    )
                    telemetryMetricCell(
                        label: AMRLocalization.string("signal.lufs.short_term", en: "Short-Term (3s)", ru: "Краткоср. (3 с)"),
                        value: sa?.shortTermLufs.map { String(format: "%.1f LUFS", $0) } ?? "—"
                    )
                }
                HStack(spacing: 6) {
                    telemetryMetricCell(
                        label: AMRLocalization.string("signal.lufs.true_peak", en: "True Peak (4x)", ru: "Истинный пик (4x)"),
                        value: sa?.truePeakDbtp.map { String(format: "%.1f dBTP", $0) } ?? "—"
                    )
                    telemetryMetricCell(
                        label: AMRLocalization.string("signal.mastering.lra", en: "LRA Range", ru: "Диапазон LRA"),
                        value: sa?.loudnessRangeLu.map { String(format: "%.1f LU", $0) } ?? "—"
                    )
                }
                HStack(spacing: 6) {
                    telemetryMetricCell(
                        label: AMRLocalization.string("signal.mastering.width", en: "Stereo Width", ru: "Ширина стерео"),
                        value: sa.map { String(format: "%.0f%%", $0.stereoWidthPercent) } ?? "—"
                    )
                    telemetryMetricCell(
                        label: AMRLocalization.string("signal.mastering.balance", en: "L/R Balance • ISP", ru: "Баланс L/R • ISP"),
                        value: sa.map { String(format: "%+.1f dB • %d", $0.channelBalanceDb, $0.ispClipCount) } ?? "—"
                    )
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(AMRLocalization.string("signal.phase.title", en: "Stereo Phase Correlation", ru: "Фазовый коррелометр стереопанорамы"))
                        .font(.caption2)
                        .foregroundStyle(OLEDTheme.secondaryText)
                    Spacer()
                    Text(verbatim: String(format: "%+.2f", phase))
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(phaseReadoutColor)
                }

                PhaseCorrelationMeterBar(phase: phase)
                    .frame(height: 10)

                HStack {
                    Text(AMRLocalization.string("signal.phase.anti", en: "-1.0 Out of Phase", ru: "-1.0 Противофаза"))
                    Spacer()
                    Text(AMRLocalization.string("signal.phase.stereo", en: "0.0 Stereo", ru: "0.0 Стерео"))
                    Spacer()
                    Text(AMRLocalization.string("signal.phase.mono", en: "+1.0 Mono", ru: "+1.0 Моно"))
                }
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(OLEDTheme.tertiaryText)
            }
            .padding(.top, 4)
        }
        .padding(14)
        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
        )
    }
}

/// 1:1 Bipolar Stereo Phase Correlation Meter (`-1.0 ... 0.0 ... +1.0`) matching AMRMac's `#phase-meter-fill`.
private struct PhaseCorrelationMeterBar: View {
    let phase: Double

    var body: some View {
        let clamped = max(-1.0, min(1.0, phase))
        Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: true) { context, size in
            let trackHeight: CGFloat = 8
            let trackY = (size.height - trackHeight) * 0.5
            let trackRect = CGRect(x: 0, y: trackY, width: size.width, height: trackHeight)
            let trackPath = Path(roundedRect: trackRect, cornerRadius: trackHeight * 0.5)

            // 1. Base track + subtle left-half out-of-phase zone
            context.fill(trackPath, with: .color(Color(red: 25 / 255, green: 25 / 255, blue: 32 / 255)))

            context.drawLayer { layer in
                layer.clip(to: trackPath)
                let negZoneRect = CGRect(x: 0, y: trackY, width: size.width * 0.5, height: trackHeight)
                layer.fill(
                    Path(negZoneRect),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 1.0, green: 69 / 255, blue: 58 / 255).opacity(0.18),
                            Color(red: 1.0, green: 159 / 255, blue: 10 / 255).opacity(0.05)
                        ]),
                        startPoint: CGPoint(x: 0, y: trackY),
                        endPoint: CGPoint(x: size.width * 0.5, y: trackY)
                    )
                )

                // 2. Bipolar fill bar extending from 0.0 center (`50%`) to current phase
                let centerX = size.width * 0.5
                if clamped >= 0 {
                    let fillWidth = max(2, centerX * CGFloat(clamped))
                    let fillRect = CGRect(x: centerX, y: trackY, width: fillWidth, height: trackHeight)
                    layer.fill(
                        Path(roundedRect: fillRect, cornerRadius: trackHeight * 0.5),
                        with: .linearGradient(
                            Gradient(colors: [
                                Color(red: 100 / 255, green: 210 / 255, blue: 1.0),
                                Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
                            ]),
                            startPoint: CGPoint(x: centerX, y: trackY),
                            endPoint: CGPoint(x: centerX + fillWidth, y: trackY)
                        )
                    )
                } else {
                    let fillWidth = max(2, centerX * CGFloat(abs(clamped)))
                    let fillRect = CGRect(x: centerX - fillWidth, y: trackY, width: fillWidth, height: trackHeight)
                    layer.fill(
                        Path(roundedRect: fillRect, cornerRadius: trackHeight * 0.5),
                        with: .linearGradient(
                            Gradient(colors: [
                                Color(red: 1.0, green: 69 / 255, blue: 58 / 255),
                                Color(red: 1.0, green: 159 / 255, blue: 10 / 255)
                            ]),
                            startPoint: CGPoint(x: centerX - fillWidth, y: trackY),
                            endPoint: CGPoint(x: centerX, y: trackY)
                        )
                    )
                }
            }

            context.stroke(trackPath, with: .color(Color(red: 39 / 255, green: 39 / 255, blue: 50 / 255)), lineWidth: 1)

            // 3. Center `0.0` tick
            let centerTick = CGRect(x: size.width * 0.5 - 0.75, y: trackY - 1, width: 1.5, height: trackHeight + 2)
            context.fill(Path(centerTick), with: .color(Color.white.opacity(0.5)))

            // 4. Luminous white indicator dot
            let norm = CGFloat((clamped + 1.0) * 0.5)
            let dotRadius: CGFloat = 4.2
            let dotCenterX = max(dotRadius, min(size.width - dotRadius, size.width * norm))
            let dotCenterY = size.height * 0.5
            let glowRect = CGRect(x: dotCenterX - 6.5, y: dotCenterY - 6.5, width: 13, height: 13)
            context.fill(
                Path(ellipseIn: glowRect),
                with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.55), .clear]),
                    center: CGPoint(x: dotCenterX, y: dotCenterY),
                    startRadius: 1,
                    endRadius: 6.5
                )
            )
            let dotRect = CGRect(x: dotCenterX - dotRadius, y: dotCenterY - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
            context.fill(Path(ellipseIn: dotRect), with: .color(.white))
        }
    }
}

private func telemetryMetricCell(label: String, value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        Text(label)
            .font(.system(size: 9.5))
            .foregroundStyle(OLEDTheme.secondaryText)
            .lineLimit(1)
        Text(value)
            .font(.system(size: 12, weight: .bold, design: .monospaced))
            .foregroundStyle(OLEDTheme.primaryText)
            .lineLimit(1)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(8)
    .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    .overlay(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
    )
}
