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

    @State private var calibrator = RoomMicrophoneCalibrator()
    @State private var showAudioFileImporter = false
    @State private var showRenameProfileAlert = false
    @State private var renameProfileDraft = ""
    @State private var showDeleteProfileConfirm = false

    public init(session: AMRSessionStore) {
        self.session = session
    }

    private var isBitPerfect: Bool {
        session.playerStatus.isBitPerfect ?? true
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

    private var canModifySettings: Bool {
        session.deviceAuth?.allowLibraryModification ?? true
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if horizontalSizeClass == .regular {
                        HStack(alignment: .top, spacing: 18) {
                            leftPipelineColumn
                                .frame(maxWidth: .infinity)
                            rightTelemetryColumn
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(spacing: 16) {
                            leftPipelineColumn
                            rightTelemetryColumn
                        }
                    }
                }
                .padding(16)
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
        .amrObserveSpectralRTA(session: session)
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
            Button(AMRLocalization.string("common.delete", en: "Delete Profile", ru: "Удалить профиль"), role: .destructive) {
                if let profId = session.roomAcousticState?.activeProfile?.id {
                    Task { await session.deleteRoomProfile(id: profId) }
                }
            }
            Button(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"), role: .cancel) {}
        }
    }

    // MARK: - Left Column: Audio Pipeline Nodes

    private var leftPipelineColumn: some View {
        VStack(spacing: 0) {
            verifiedSummaryBanner
                .padding(.bottom, 14)

            sourceNodeCard
            nodeConnector(activeColor: isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE)

            engineAndPlaybackControlsCard
            nodeConnector(activeColor: isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE)

            outputDACNodeCard

            if session.playerStatus.isExternalAmpActive, let ampName = session.playerStatus.ampBrandName {
                nodeConnector(activeColor: OLEDTheme.emerald)
                amplifierNodeCard(name: ampName)
            }

            if session.wledSettings != nil {
                nodeConnector(activeColor: OLEDTheme.brandPink)
                wledAmbilightCard
            }
        }
    }

    private var verifiedSummaryBanner: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill((isBitPerfect ? OLEDTheme.emerald : OLEDTheme.amberWarn).opacity(0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: isBitPerfect ? "checkmark.seal.fill" : "waveform.path.ecg")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(isBitPerfect ? OLEDTheme.emerald : OLEDTheme.amberWarn)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(
                    isBitPerfect
                        ? AMRLocalization.string("signal.banner.bitperfect", en: "Bit-Perfect Verified", ru: "Bit-Perfect подтверждён")
                        : AMRLocalization.string("signal.banner.dsp", en: "64-Bit Studio Processing Active", ru: "Активна 64-битная студийная обработка")
                )
                .font(.subheadline.weight(.bold))
                .foregroundStyle(isBitPerfect ? OLEDTheme.emerald : OLEDTheme.amberWarn)

                Text(
                    isBitPerfect
                        ? AMRLocalization.string("signal.desc.bitperfect", en: "DAC clock is hardware-locked to the stream. Zero sample-rate or bit-depth degradation.", ru: "Частота ЦАП аппаратно синхронизирована с потоком. Деградация разрядности исключена.")
                        : AMRLocalization.string("signal.desc.dsp", en: "High-precision 64-bit floating-point pipeline active before DAC hardware output.", ru: "Активен 64-битный тракт обработки перед выводом на аппаратный ЦАП.")
                )
                .font(.caption)
                .foregroundStyle(OLEDTheme.secondaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            (isBitPerfect ? OLEDTheme.emerald : OLEDTheme.amberWarn).opacity(0.08),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke((isBitPerfect ? OLEDTheme.emerald : OLEDTheme.amberWarn).opacity(0.28), lineWidth: 1)
        )
    }

    private var sourceNodeCard: some View {
        let rate = session.playerStatus.sourceSampleRate ?? Int(session.playerStatus.audioDeviceSampleRate ?? 48000)
        let bits = session.playerStatus.sourceBitDepth ?? session.playerStatus.audioDeviceBitDepth ?? 24
        let kbps = session.playerStatus.sourceBitRate
        let qualityRaw = session.playerStatus.audioQuality
        let isLossy = qualityRaw.localizedCaseInsensitiveContains("AAC") || qualityRaw.localizedCaseInsensitiveContains("MP3")
        let formatLabel: String = {
            if qualityRaw.localizedCaseInsensitiveContains("FLAC") { return "FLAC Lossless" }
            if qualityRaw.localizedCaseInsensitiveContains("WAV") { return "WAV PCM" }
            if qualityRaw.localizedCaseInsensitiveContains("AIFF") { return "AIFF PCM" }
            if qualityRaw.localizedCaseInsensitiveContains("DSD") { return "DSD" }
            if qualityRaw.localizedCaseInsensitiveContains("AAC") { return "AAC" }
            if qualityRaw.localizedCaseInsensitiveContains("MP3") { return "MP3" }
            return "ALAC Lossless"
        }()
        let sourceTitle = (session.playerStatus.track?.isLocal == true)
            ? AMRLocalization.string("signal.source.local_or_am", en: "Music Library", ru: "Медиатека Music")
            : "Apple Music"

        return signalNodeCard(
            badge: AMRLocalization.string("signal.node.source", en: "SOURCE", ru: "ИСТОЧНИК"),
            formatTag: formatLabel,
            formatColor: isLossy ? OLEDTheme.amberWarn : OLEDTheme.emerald,
            dotColor: isLossy ? OLEDTheme.amberWarn : OLEDTheme.emerald,
            title: sourceTitle
        ) {
            WrappingPillsLayout(spacing: 6) {
                specPill(
                    isLossy ? "LOSSY" : "LOSSLESS",
                    fg: isLossy ? OLEDTheme.amberWarn : OLEDTheme.emerald,
                    bg: (isLossy ? OLEDTheme.amberWarn : OLEDTheme.emerald).opacity(0.13)
                )
                specPill(String(format: "%d-bit / %.1f kHz", bits, Double(rate) / 1000.0), fg: OLEDTheme.primaryText, bg: OLEDTheme.cyanICE.opacity(0.14), mono: true)
                if let kbps, kbps > 0 {
                    specPill("\(kbps) kbps", fg: OLEDTheme.primaryText.opacity(0.86), bg: OLEDTheme.subtleFill, mono: true)
                }
                if let dr = session.playerStatus.spectralAnalysis?.ttDrScore {
                    specPill("DR\(dr)", fg: OLEDTheme.emerald, bg: OLEDTheme.emerald.opacity(0.13), mono: true)
                }
                if let dsp = session.dspSettings, dsp.mode != "passthrough" {
                    let target = dsp.mode == "sdm_dop" ? "→ DSD\(dsp.dsdRate)" : "→ \(dsp.outputSampleRate / 1000) kHz"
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
        let hog = session.dspSettings?.isHogMode ?? session.playerStatus.dspIsHogMode ?? true
        let intMode = session.dspSettings?.isIntegerMode ?? session.playerStatus.dspIsIntegerMode ?? true
        let cpu = session.dspSettings?.cpuLoadPercent ?? session.playerStatus.dspCpuLoadPercent ?? 0.4
        let buf = session.dspSettings?.ringBufferFillPercent ?? session.playerStatus.dspRingBufferFillPercent ?? 50.0

        return signalNodeCard(
            badge: AMRLocalization.string("signal.node.engine", en: "AUDIO ENGINE", ru: "АУДИОДВИЖОК"),
            formatTag: isBitPerfect ? "0.0 dB FS" : "DSP Active",
            formatColor: isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE,
            dotColor: isBitPerfect ? OLEDTheme.emerald : OLEDTheme.cyanICE,
            title: "AMR CoreAudio Engine"
        ) {
            Text(
                String(
                    format: "%@ • %@ • CPU %.1f%% • %@ %d%%",
                    hog ? "Hog Mode" : "Shared Mode",
                    intMode ? "Integer" : "Float",
                    cpu,
                    AMRLocalization.string("signal.buffer", en: "Buffer", ru: "Буфер"),
                    Int(buf.rounded())
                )
            )
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundStyle(OLEDTheme.cyanICE)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OLEDTheme.cyanICE.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            Divider().background(OLEDTheme.hairlineBorder).padding(.vertical, 4)

            if let dsp = session.dspSettings, !dsp.presets.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(AMRLocalization.string("signal.dsp_preset", en: "DSP Preset", ru: "Пресет DSP"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(OLEDTheme.secondaryText)

                    Menu {
                        ForEach(dsp.presets) { preset in
                            let eligible = session.canSelectDSPPreset(preset)
                            Button {
                                HapticsManager.selection()
                                Task { await session.selectDSPPreset(preset) }
                            } label: {
                                if preset.id == dsp.activePresetId || preset.name == dsp.activePresetName {
                                    Label(preset.name, systemImage: "checkmark")
                                } else {
                                    Text(preset.name)
                                }
                            }
                            .disabled(!eligible)
                        }
                    } label: {
                        selectorLabel(text: dsp.activePresetName)
                    }
                    .disabled(!canSelectDSP || dsp.isDlnaActive)
                    .opacity((canSelectDSP && !dsp.isDlnaActive) ? 1.0 : 0.55)

                    if !dsp.activePresetSubtitle.isEmpty {
                        Text(dsp.activePresetSubtitle)
                            .font(.caption2)
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                }
            }

            if let mastering = session.masteringRestoration {
                masteringPickerRow(
                    title: AMRLocalization.string("signal.declipper", en: "⚡️ De-Clipper Restoration", ru: "⚡️ Реставратор клиппинга (De-Clipper)"),
                    badge: mastering.declipEnabled ? mastering.declipMode.uppercased() : "100% Bit-Perfect",
                    badgeActive: mastering.declipEnabled,
                    currentId: mastering.declipMode,
                    options: mastering.declipModes,
                    isEnabled: canSelectDSP
                ) { chosenId in
                    Task { await session.setMasteringDeclipMode(chosenId) }
                }

                masteringPickerRow(
                    title: AMRLocalization.string("signal.deesser", en: "💎 Weiss De-Esser", ru: "💎 Де-эссер (Weiss De-Esser)"),
                    badge: mastering.deesserEnabled ? mastering.deesserMode.uppercased() : "100% Bit-Perfect",
                    badgeActive: mastering.deesserEnabled,
                    currentId: mastering.deesserMode,
                    options: mastering.deesserModes,
                    isEnabled: canSelectDSP
                ) { chosenId in
                    Task { await session.setMasteringDeesserMode(chosenId) }
                }
            }

            if let drc = session.lateNightDRC {
                masteringPickerRow(
                    title: AMRLocalization.string("signal.drc", en: "🌙 Late Night Mode (DRC)", ru: "🌙 Ночной режим (DRC)"),
                    badge: drc.enabled ? drc.mode.uppercased() : "100% Bit-Perfect",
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

    private var outputDACNodeCard: some View {
        let dacName = session.playerStatus.audioDeviceName ?? session.audioDevices?.currentDevice?.name ?? "System Output"
        let rateHz = Int(session.playerStatus.audioDeviceSampleRate ?? session.audioDevices?.currentDevice?.currentSampleRate ?? 48000)
        let isDLNA = session.playerStatus.isDlnaActive ?? session.dspSettings?.isDlnaActive ?? false

        return signalNodeCard(
            badge: AMRLocalization.string("signal.node.dac", en: "OUTPUT DAC", ru: "ВЫХОДНОЙ ЦАП"),
            formatTag: isDLNA
                ? "DLNA / UPnP"
                : AMRLocalization.format("unit.khz", en: "%.1f kHz", ru: "%.1f кГц", Double(rateHz) / 1000.0),
            formatColor: OLEDTheme.cyanICE,
            dotColor: OLEDTheme.emerald,
            title: dacName
        ) {
            if let devices = session.audioDevices?.devices, !devices.isEmpty, canSelectDAC {
                Menu {
                    ForEach(devices) { dev in
                        Button {
                            HapticsManager.selection()
                            Task { await session.selectAudioDevice(dev) }
                        } label: {
                            if session.audioDevices?.currentDevice?.uid == dev.uid {
                                Label(dev.name, systemImage: "checkmark")
                            } else {
                                Text(verbatim: dev.name)
                            }
                        }
                    }
                } label: {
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
            } else {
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

            if canSelectDAC {
                Divider().background(OLEDTheme.hairlineBorder).padding(.vertical, 4)

                VStack(spacing: 8) {
                    compactToggleRow(
                        title: AMRLocalization.string("signal.voice_ducking", en: "Instant Voice / Call Ducking (-80%)", ru: "Быстрое приглушение звука (-80%)"),
                        isOn: session.isDuckingActive
                    ) { next in
                        Task { await session.setVoiceDucking(next) }
                    }

                    compactToggleRow(
                        title: AMRLocalization.string("signal.lock_volume_100", en: "100% Bit-Perfect Volume Lock", ru: "Блокировка громкости 100% (Bit-Perfect)"),
                        isOn: session.playerStatus.isVolumeLockedTo100
                    ) { next in
                        Task { await session.setLockVolume100(next) }
                    }

                    compactToggleRow(
                        title: AMRLocalization.string("signal.dac_guard", en: "DAC Sample-Rate Muting Guard", ru: "Защита ЦАП от щелчков (Muting Guard)"),
                        isOn: session.playerStatus.isDacMutingGuardEnabled ?? false
                    ) { next in
                        Task { await session.setDACMutingGuard(next) }
                    }

                    compactToggleRow(
                        title: AMRLocalization.string("signal.dlna_discovery", en: "BluOS / DLNA Network Renderers", ru: "Поиск сетевых плееров BluOS / DLNA"),
                        isOn: session.dlnaDiscoveryStatus.enabled
                    ) { next in
                        Task { await session.setDLNADiscovery(next) }
                    }

                    compactToggleRow(
                        title: AMRLocalization.string("signal.local_dmr", en: "Local UPnP Media Renderer (DMR)", ru: "Локальный UPnP приёмник на Mac (DMR)"),
                        isOn: session.localDMRStatus.enabled
                    ) { next in
                        Task { await session.setLocalDMR(next) }
                    }
                }
            }
        }
    }

    private func amplifierNodeCard(name: String) -> some View {
        signalNodeCard(
            badge: AMRLocalization.string("signal.node.amp", en: "AMPLIFIER", ru: "УСИЛИТЕЛЬ"),
            formatTag: "\(session.playerStatus.effectiveVolume)%",
            formatColor: (session.playerStatus.ampMuted ?? false) ? OLEDTheme.amberWarn : OLEDTheme.emerald,
            dotColor: (session.playerStatus.ampConnected ?? true) ? OLEDTheme.emerald : OLEDTheme.amberWarn,
            title: name
        ) {
            WrappingPillsLayout(spacing: 6) {
                specPill(
                    AMRLocalization.format("signal.amp_limit_pill", en: "Max %d%%", ru: "Лимит %d%%", session.playerStatus.effectiveMaxVolume),
                    fg: OLEDTheme.primaryText,
                    bg: OLEDTheme.subtleFill,
                    mono: true
                )
                if session.playerStatus.ampSoundCheckEnabled == true,
                   let scDb = session.playerStatus.ampSoundCheckGainDb {
                    specPill(
                        String(format: "SoundCheck %+.1f dB", scDb),
                        fg: OLEDTheme.cyanICE,
                        bg: OLEDTheme.cyanICE.opacity(0.14),
                        mono: true
                    )
                }
                if session.playerStatus.ampMuted == true {
                    specPill("MUTED", fg: OLEDTheme.amberWarn, bg: OLEDTheme.amberWarn.opacity(0.14), mono: true)
                }
            }

            Text(
                AMRLocalization.format(
                    "signal.amp_tcp_limit",
                    en: "Hardware TCP volume control • Limit up to %d%%",
                    ru: "Аппаратная громкость по TCP • Лимит до %d%%",
                    session.playerStatus.effectiveMaxVolume
                )
            )
            .font(.caption)
            .foregroundStyle(OLEDTheme.secondaryText)
        }
    }

    @ViewBuilder
    private var wledAmbilightCard: some View {
        if let wled = session.wledSettings {
            signalNodeCard(
                badge: "WLED DDP AMBILIGHT",
                formatTag: wled.enabled ? (wled.idleSleeping ? "SLEEP" : wled.mode.uppercased()) : "OFF",
                formatColor: wled.enabled ? OLEDTheme.brandPink : OLEDTheme.secondaryText,
                dotColor: wled.enabled ? OLEDTheme.brandPink : OLEDTheme.tertiaryText,
                title: wled.ip.isEmpty ? "WLED Reactive Lighting" : "WLED • \(wled.ip)"
            ) {
                compactToggleRow(
                    title: AMRLocalization.string("wled.enable", en: "Enable WLED DDP Stream", ru: "Включить подсветку WLED DDP"),
                    isOn: wled.enabled
                ) { next in
                    Task { await session.updateWLEDSettings(enabled: next) }
                }
                .disabled(!canModifySettings)

                if wled.enabled {
                    HStack(spacing: 8) {
                        Menu {
                            ForEach(["vu", "spectrum", "ambilight", "pulse", "solid", "off"], id: \.self) { m in
                                Button {
                                    HapticsManager.selection()
                                    Task { await session.updateWLEDSettings(mode: m) }
                                } label: {
                                    if wled.mode == m {
                                        Label(m.uppercased(), systemImage: "checkmark")
                                    } else {
                                        Text(m.uppercased())
                                    }
                                }
                            }
                        } label: {
                            selectorLabel(text: "\(AMRLocalization.string("wled.mode", en: "Mode", ru: "Режим")): \(wled.mode.uppercased())")
                        }

                        Menu {
                            ForEach([0, 60, 300, 900], id: \.self) { secs in
                                let label = secs == 0
                                    ? AMRLocalization.string("wled.sleep.never", en: "Never Sleep", ru: "Не выключать")
                                    : "\(secs / 60) min"
                                Button {
                                    HapticsManager.selection()
                                    Task { await session.updateWLEDSettings(idleAutoOffSeconds: secs) }
                                } label: {
                                    if wled.idleAutoOffSeconds == secs {
                                        Label(label, systemImage: "checkmark")
                                    } else {
                                        Text(label)
                                    }
                                }
                            }
                        } label: {
                            let sleepText = wled.idleAutoOffSeconds == 0
                                ? AMRLocalization.string("wled.sleep.off", en: "Auto-Off: Off", ru: "Сон: Выкл")
                                : "Auto-Off: \(max(1, wled.idleAutoOffSeconds / 60))m"
                            selectorLabel(text: sleepText)
                        }
                    }
                    .disabled(!canModifySettings)
                }
            }
        }
    }

    // MARK: - Right Column: Room Auto-PEQ, Spectral FFT & EBU R128

    private var rightTelemetryColumn: some View {
        VStack(spacing: 14) {
            roomAutoPEQCard
            spectralVerifierCard
            masteringDynamicsCard
        }
    }

    @ViewBuilder
    private var roomAutoPEQCard: some View {
        let room = session.roomAcousticState ?? RoomAcousticState()
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AMRLocalization.string("signal.room_peq.header", en: "ROOM FR • AUTO-PEQ 64-BIT", ru: "АЧХ КОМНАТЫ • AUTO-PEQ 64-BIT"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .singleLineNoWrap()
                Spacer()
                if calibrator.isExternalUSBMic && calibrator.isRunning {
                    specPill("USB MIC", fg: OLEDTheme.cyanICE, bg: OLEDTheme.cyanICE.opacity(0.16), mono: true)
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
                    Menu {
                        ForEach(room.profiles) { prof in
                            Button {
                                HapticsManager.selection()
                                Task { await session.selectRoomProfile(id: prof.id) }
                            } label: {
                                if prof.id == room.activeProfileId {
                                    Label(prof.name, systemImage: "checkmark")
                                } else {
                                    Text(prof.name)
                                }
                            }
                        }
                    } label: {
                        selectorLabel(text: room.activeProfile?.name ?? "Room Profile")
                    }
                    .disabled(!(canSelectDSP || canMeasureRoom))

                    if canMeasureRoom, let activeProf = room.activeProfile {
                        Menu {
                            Button {
                                renameProfileDraft = activeProf.name
                                showRenameProfileAlert = true
                            } label: {
                                Label(AMRLocalization.string("common.rename", en: "Rename Profile", ru: "Переименовать"), systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                showDeleteProfileConfirm = true
                            } label: {
                                Label(AMRLocalization.string("common.delete", en: "Delete Profile", ru: "Удалить"), systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(OLEDTheme.secondaryText)
                                .frame(width: 32, height: 32)
                                .background(OLEDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                        }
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
                    name: "Live Mic",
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
                                String(format: "Preamp %.1f dB", prof.preampGainDB),
                                fg: OLEDTheme.cyanICE,
                                bg: OLEDTheme.cyanICE.opacity(0.12),
                                mono: true
                            )
                        }
                        ForEach(prof.eqBands) { band in
                            let freqLabel = band.frequencyHz >= 1000
                                ? String(format: "%.1fk", band.frequencyHz / 1000.0)
                                : "\(Int(band.frequencyHz.rounded()))Hz"
                            specPill(
                                String(format: "%@ %+.1fdB Q%.1f", freqLabel, band.gainDB, band.q),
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

    private var spectralVerifierCard: some View {
        let sa = session.playerStatus.spectralAnalysis
        let isAuthentic = sa?.isAuthentic ?? true
        let sampleRate = sa?.sampleRate ?? session.playerStatus.sourceSampleRate ?? 192000

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AMRLocalization.string("signal.spectral.header", en: "SPECTRAL VERIFIER • vDSP FFT", ru: "СПЕКТРАЛЬНЫЙ ВЕРИФИКАТОР • vDSP FFT"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.secondaryText)
                    .singleLineNoWrap()
                Spacer()
                Text(
                    isAuthentic
                        ? AMRLocalization.string("signal.spectral.badge_true", en: "TRUE HI-RES", ru: "TRUE HI-RES")
                        : AMRLocalization.string("signal.spectral.badge_check", en: "CHECK", ru: "ПРОВЕРКА")
                )
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(isAuthentic ? OLEDTheme.emerald : OLEDTheme.amberWarn)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background((isAuthentic ? OLEDTheme.emerald : OLEDTheme.amberWarn).opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            }

            Text(verbatim: sa?.verdictTitle ?? AMRLocalization.string("signal.spectral.default_verdict", en: "Verified True Hi-Res", ru: "Подлинный Hi-Res"))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(OLEDTheme.primaryText)

            SpectralRTAView(
                levels: session.rtaLevels,
                sampleRateHz: sampleRate,
                isAuthenticHiRes: isAuthentic,
                style: .instrument
            )

            HStack(spacing: 6) {
                metricBox(
                    label: AMRLocalization.string("signal.spectral.hf_band", en: "HF Band", ru: "Полоса ВЧ"),
                    value: sa.map {
                        AMRLocalization.format("unit.khz", en: "%.1f kHz", ru: "%.1f кГц", $0.cutoffFrequencyHz / 1000.0)
                    } ?? "—"
                )
                metricBox(
                    label: AMRLocalization.string("signal.spectral.ultrasonic", en: "Ultrasonic >22k", ru: "Ультразвук >22k"),
                    value: sa.map { String(format: "%.1f dBFS", $0.ultrasonicEnergyDb) } ?? "—"
                )
                metricBox(
                    label: AMRLocalization.string("signal.spectral.lsb", en: "LSB Depth", ru: "Разрядность LSB"),
                    value: sa.map {
                        let base = AMRLocalization.format("unit.bit_depth", en: "%d-bit", ru: "%d-бит", $0.effectiveBitDepth)
                        return $0.isZeroPadded ? "\(base) (Padded)" : base
                    } ?? AMRLocalization.format("unit.bit_depth", en: "%d-bit", ru: "%d-бит", 24)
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
                .stroke((isAuthentic ? OLEDTheme.emerald : OLEDTheme.amberWarn).opacity(0.3), lineWidth: 1)
        )
    }

    private var masteringDynamicsCard: some View {
        let sa = session.playerStatus.spectralAnalysis
        let dr = sa?.ttDrScore
        let phase = max(-1.0, min(1.0, sa?.phaseCorrelation ?? 0.72))

        return VStack(alignment: .leading, spacing: 10) {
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

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                metricBox(
                    label: AMRLocalization.string("signal.lufs.integrated", en: "Integrated", ru: "Интегральная"),
                    value: sa?.integratedLufs.map { String(format: "%.1f LUFS", $0) } ?? "—"
                )
                metricBox(
                    label: AMRLocalization.string("signal.lufs.short_term", en: "Short-Term (3s)", ru: "Краткосрочн. (3с)"),
                    value: sa?.shortTermLufs.map { String(format: "%.1f LUFS", $0) } ?? "—"
                )
                metricBox(
                    label: AMRLocalization.string("signal.lufs.true_peak", en: "True Peak (4x)", ru: "Истинный пик (4x)"),
                    value: sa?.truePeakDbtp.map { String(format: "%.1f dBTP", $0) } ?? "—"
                )
                metricBox(
                    label: AMRLocalization.string("signal.mastering.lra", en: "LRA Range", ru: "Диапазон LRA"),
                    value: sa?.loudnessRangeLu.map { String(format: "%.1f LU", $0) } ?? "—"
                )
                metricBox(
                    label: AMRLocalization.string("signal.mastering.width", en: "Stereo Width", ru: "Ширина стерео"),
                    value: sa.map { String(format: "%.0f%%", $0.stereoWidthPercent) } ?? "—"
                )
                metricBox(
                    label: AMRLocalization.string("signal.mastering.balance", en: "L/R Balance • ISP", ru: "Баланс L/R • ISP"),
                    value: sa.map { String(format: "%+.1f dB • %d", $0.channelBalanceDb, $0.ispClipCount) } ?? "—"
                )
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(AMRLocalization.string("signal.phase.title", en: "Stereo Phase Correlation", ru: "Фазовый коррелометр стереопанорамы"))
                        .font(.caption2)
                        .foregroundStyle(OLEDTheme.secondaryText)
                    Spacer()
                    Text(verbatim: String(format: "%+.2f", phase))
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(phase >= 0 ? OLEDTheme.emerald : OLEDTheme.amberWarn)
                }

                GeometryReader { geo in
                    let norm = (phase + 1.0) / 2.0
                    let posX = max(4, min(geo.size.width - 4, geo.size.width * CGFloat(norm)))
                    ZStack(alignment: .leading) {
                        Capsule().fill(OLEDTheme.subtleFill)
                        Rectangle()
                            .fill(OLEDTheme.borderBright)
                            .frame(width: 1)
                            .position(x: geo.size.width * 0.5, y: 4)
                        Circle()
                            .fill(phase >= 0 ? OLEDTheme.emerald : OLEDTheme.amberWarn)
                            .frame(width: 8, height: 8)
                            .position(x: posX, y: 4)
                    }
                }
                .frame(height: 8)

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

    // MARK: - Building Blocks

    private func compactToggleRow(title: String, isOn: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        Toggle(
            isOn: Binding(
                get: { isOn },
                set: { next in
                    HapticsManager.selection()
                    onChange(next)
                }
            )
        ) {
            Text(title)
                .font(.caption)
                .foregroundStyle(OLEDTheme.primaryText.opacity(0.9))
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .tint(OLEDTheme.emerald)
    }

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
                Menu {
                    ForEach(options) { opt in
                        Button {
                            HapticsManager.selection()
                            onSelect(opt.id)
                        } label: {
                            if opt.id == currentId {
                                Label(opt.title, systemImage: "checkmark")
                            } else {
                                Text(opt.title)
                            }
                        }
                    }
                } label: {
                    let selectedTitle = options.first(where: { $0.id == currentId })?.title ?? currentId
                    selectorLabel(text: selectedTitle)
                }
                .disabled(!isEnabled)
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

    private func metricBox(label: String, value: String) -> some View {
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
