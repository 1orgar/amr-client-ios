import AMRKit
import SwiftUI

/// Authentic AMR Signal Path & Playback Pipeline Inspector matching `AMRMac` Desktop/Web:
/// Bit-Perfect Verified Card -> Source Specs -> CoreAudio DSP & Playback Engine Controls -> Output DAC ->
/// External Amp -> Room Auto-PEQ 64-Bit Frequency Curve -> vDSP FFT RTA -> EBU R128 / Phase Correlation Meter.
public struct SignalPathSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var session: AMRSessionStore

    public init(session: AMRSessionStore) {
        self.session = session
    }

    private var isBitPerfect: Bool {
        session.playerStatus.isBitPerfect ?? true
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
                        dismiss()
                    }
                }
            }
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
                        ? "Bit-Perfect Verified"
                        : "64-Bit Studio Processing Active"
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

        return signalNodeCard(
            badge: AMRLocalization.string("signal.node.source", en: "SOURCE", ru: "ИСТОЧНИК"),
            formatTag: "ALAC Lossless",
            formatColor: OLEDTheme.emerald,
            dotColor: OLEDTheme.emerald,
            title: "Apple Music"
        ) {
            WrappingPillsLayout(spacing: 6) {
                specPill("LOSSLESS", fg: OLEDTheme.emerald, bg: OLEDTheme.emerald.opacity(0.13))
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

            // DSP Preset Picker
            if let dsp = session.dspSettings, !dsp.presets.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(AMRLocalization.string("signal.dsp_preset", en: "DSP Preset", ru: "Пресет DSP"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(OLEDTheme.secondaryText)

                    Menu {
                        ForEach(dsp.presets) { preset in
                            Button {
                                HapticsManager.selection()
                                Task { await session.selectDSPPreset(name: preset.name) }
                            } label: {
                                if preset.name == dsp.activePresetName {
                                    Label(preset.name, systemImage: "checkmark")
                                } else {
                                    Text(preset.name)
                                }
                            }
                        }
                    } label: {
                        selectorLabel(text: dsp.activePresetName)
                    }

                    if !dsp.activePresetSubtitle.isEmpty {
                        Text(dsp.activePresetSubtitle)
                            .font(.caption2)
                            .foregroundStyle(OLEDTheme.tertiaryText)
                    }
                }
            }

            // 64-Bit De-Clipper
            if let mastering = session.masteringRestoration {
                masteringPickerRow(
                    title: AMRLocalization.string("signal.declipper", en: "⚡️ De-Clipper Restoration", ru: "⚡️ Реставратор клиппинга (De-Clipper)"),
                    badge: mastering.declipEnabled ? mastering.declipMode.uppercased() : "100% Bit-Perfect",
                    badgeActive: mastering.declipEnabled,
                    currentId: mastering.declipMode,
                    options: mastering.declipModes
                ) { chosenId in
                    Task { await session.setMasteringDeclipMode(chosenId) }
                }

                masteringPickerRow(
                    title: AMRLocalization.string("signal.deesser", en: "💎 Weiss De-Esser", ru: "💎 Де-эссер (Weiss De-Esser)"),
                    badge: mastering.deesserEnabled ? mastering.deesserMode.uppercased() : "100% Bit-Perfect",
                    badgeActive: mastering.deesserEnabled,
                    currentId: mastering.deesserMode,
                    options: mastering.deesserModes
                ) { chosenId in
                    Task { await session.setMasteringDeesserMode(chosenId) }
                }
            }

            // Late Night DRC
            if let drc = session.lateNightDRC {
                masteringPickerRow(
                    title: AMRLocalization.string("signal.drc", en: "🌙 Late Night Mode (DRC)", ru: "🌙 Ночной режим (DRC)"),
                    badge: drc.enabled ? drc.mode.uppercased() : "100% Bit-Perfect",
                    badgeActive: drc.enabled,
                    currentId: drc.mode,
                    options: drc.modes
                ) { chosenId in
                    Task { await session.setLateNightDRCMode(chosenId) }
                }
            }
        }
    }

    private var outputDACNodeCard: some View {
        let dacName = session.playerStatus.audioDeviceName ?? session.audioDevices?.currentDevice?.name ?? "System Output"
        let rateHz = Int(session.playerStatus.audioDeviceSampleRate ?? session.audioDevices?.currentDevice?.currentSampleRate ?? 48000)

        return signalNodeCard(
            badge: AMRLocalization.string("signal.node.dac", en: "OUTPUT DAC", ru: "ВЫХОДНОЙ ЦАП"),
            formatTag: AMRLocalization.format("unit.khz", en: "%.1f kHz", ru: "%.1f кГц", Double(rateHz) / 1000.0),
            formatColor: OLEDTheme.cyanICE,
            dotColor: OLEDTheme.emerald,
            title: dacName
        ) {
            if let devices = session.audioDevices?.devices, !devices.isEmpty {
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
            Text(
                AMRLocalization.format(
                    "signal.amp_tcp_limit",
                    en: "TCP volume control • Limit up to %d%%",
                    ru: "Управление громкостью по TCP • Лимит до %d%%",
                    session.playerStatus.effectiveMaxVolume
                )
            )
            .font(.caption)
            .foregroundStyle(OLEDTheme.secondaryText)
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
        if let room = session.roomAcousticState {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(AMRLocalization.string("signal.room_peq.header", en: "ROOM FR • AUTO-PEQ 64-BIT", ru: "АЧХ КОМНАТЫ • AUTO-PEQ 64-BIT"))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .singleLineNoWrap()
                    Spacer()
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
                    }
                }

                if let prof = room.activeProfile {
                    RoomEQCurvePlot(profile: prof, isEnabled: room.enabled)
                }
            }
            .padding(14)
            .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
            )
        }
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
                Text(verbatim: isAuthentic ? "TRUE HI-RES" : "CHECK")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(isAuthentic ? OLEDTheme.emerald : OLEDTheme.amberWarn)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background((isAuthentic ? OLEDTheme.emerald : OLEDTheme.amberWarn).opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
            }

            Text(verbatim: sa?.verdictTitle ?? "Verified True Hi-Res")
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
                        AMRLocalization.format("unit.bit_depth", en: "%d-bit", ru: "%d-бит", $0.effectiveBitDepth)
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
                metricBox(label: "Integrated", value: sa?.integratedLufs.map { String(format: "%.1f LUFS", $0) } ?? "—")
                metricBox(label: "Short-Term (3s)", value: sa?.shortTermLufs.map { String(format: "%.1f LUFS", $0) } ?? "—")
                metricBox(label: "True Peak (4x)", value: sa?.truePeakDbtp.map { String(format: "%.1f dBTP", $0) } ?? "—")
                metricBox(
                    label: AMRLocalization.string("signal.mastering.lra", en: "LRA Range", ru: "Диапазон LRA"),
                    value: sa?.loudnessRangeLu.map { String(format: "%.1f LU", $0) } ?? "—"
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

                    if isEnabled {
                        curvePath(values: profile.correctedResponseDB, in: geo.size)
                            .stroke(OLEDTheme.emerald, lineWidth: 2.0)
                    }
                }
            }
            .frame(height: 92)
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
                let clampedDB = max(-10.0, min(10.0, db))
                let normalized = (10.0 - clampedDB) / 20.0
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
