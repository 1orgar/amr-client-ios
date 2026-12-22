import AMRKit
import SwiftUI
import WatchKit

/// Audiophile control hub on Apple Watch: External Amp / Volume, Signal Path status,
/// Late Night DRC, Voice Ducking, Stop After Current, DSP presets, and Server connection controls.
struct WatchAudioControlView: View {
    @Bindable var session: AMRSessionStore
    @Bindable var companionBridge: AMRWatchCompanionBridge

    private var status: PlayerStatus { session.playerStatus }
    private var canControlAmp: Bool {
        session.isDemoMode || (session.deviceAuth?.allowLibraryModification ?? true)
    }
    private var canControlLateNight: Bool {
        session.isDemoMode || (session.deviceAuth?.allowLateNightMode ?? true)
    }
    private var canAdjustVolume: Bool {
        status.isVolumeControlAvailable
            && session.isExternalAmpVolumeInteractive
            && (!status.isExternalAmpActive || canControlAmp)
    }
    private var canSwitchDSP: Bool {
        let userAllowed = session.isDemoMode || (session.deviceAuth?.allowDSPPresetSelection == true)
        guard userAllowed, let dsp = session.dspSettings else { return false }
        let isNetDspCapable = session.isNetworkDSPCapableOutput
        if !isNetDspCapable && (dsp.isBlockedNetworkDevice || status.isDlnaActive == true) {
            return false
        }
        return dsp.usbDacAvailable || isNetDspCapable
    }

    var body: some View {
        NavigationStack {
            List {
                // Volume & External Amplifier
                Section(status.isExternalAmpActive
                        ? (status.ampBrandName ?? AMRLocalization.string("watch.audio.amp", en: "Amplifier", ru: "Усилитель"))
                        : AMRLocalization.string("watch.audio.volume", en: "Volume", ru: "Громкость")) {
                    if status.isVolumeControlAvailable {
                        HStack(spacing: 6) {
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                Task { await session.stepVolume(by: -2) }
                            } label: {
                                Image(systemName: "minus")
                                    .font(.system(size: 15, weight: .bold))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(!canAdjustVolume)
                            .accessibilityLabel(AMRLocalization.string("volume.step_down", en: "Volume -1%", ru: "Громкость -1%"))

                            Button {
                                WKInterfaceDevice.current().play(.click)
                                Task { await session.toggleMute() }
                            } label: {
                                VStack(spacing: 1) {
                                    Image(systemName: status.ampMuted == true ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                    Text("\(status.effectiveVolume)")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                }
                                .foregroundStyle(status.ampMuted == true ? .orange : .white)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(
                                    status.ampMuted == true ? Color.orange.opacity(0.24) : Color.white.opacity(0.10),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(!canAdjustVolume)
                            .accessibilityLabel(
                                status.ampMuted == true
                                    ? AMRLocalization.string("volume.unmute_a11y", en: "Unmute", ru: "Включить звук")
                                    : AMRLocalization.string("volume.mute_a11y", en: "Mute", ru: "Выключить звук")
                            )

                            Button {
                                WKInterfaceDevice.current().play(.click)
                                Task { await session.stepVolume(by: 2) }
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 15, weight: .bold))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(!canAdjustVolume)
                            .accessibilityLabel(AMRLocalization.string("volume.step_up", en: "Volume +1%", ru: "Громкость +1%"))
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                    } else {
                        Label(
                            AMRLocalization.string("watch.audio.fixed_100", en: "Bit-Perfect 100% Fixed", ru: "Bit-Perfect 100% фикс."),
                            systemImage: "lock.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }

                    if status.isExternalAmpActive && canControlAmp {
                        let ampConnected = status.ampConnected == true
                        let ampWarming = status.isAmpWarmingUp
                        if ampConnected {
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                Task { await session.toggleAmpPower() }
                            } label: {
                                HStack {
                                    Image(systemName: "power")
                                        .foregroundStyle(ampWarming ? .orange : (status.ampPoweredOn == false ? .orange : .green))
                                    Text(ampWarming
                                         ? AMRLocalization.format("amp.badge.warmup", en: "WARM-UP %ds", ru: "ПРОГРЕВ %d с", status.ampWarmupRemainingSec ?? 0)
                                         : (status.ampPoweredOn == false
                                             ? AMRLocalization.string("watch.amp.power_on", en: "Power On Amp", ru: "Включить усилитель")
                                             : AMRLocalization.string("watch.amp.standby", en: "Amp Standby", ru: "Режим ожидания")))
                                        .font(.system(size: 13, weight: .medium))
                                }
                            }
                            .disabled(ampWarming)
                        } else {
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                Task { await session.reconnectAmp() }
                            } label: {
                                HStack {
                                    Image(systemName: "arrow.clockwise")
                                        .foregroundStyle(.orange)
                                    Text(AMRLocalization.string("watch.amp.reconnect", en: "Reconnect Amp", ru: "Подключить усил."))
                                        .font(.system(size: 13, weight: .medium))
                                }
                            }
                        }
                    }
                }

                // Quick Listening Modes
                Section(AMRLocalization.string("watch.audio.modes", en: "Audio Modes", ru: "Аудиорежимы")) {
                    if canControlLateNight {
                        Toggle(isOn: Binding(
                            get: { status.lateNightDrcEnabled == true },
                            set: { newValue in
                                WKInterfaceDevice.current().play(.click)
                                Task { await session.toggleLateNightDRC(newValue) }
                            }
                        )) {
                            Label(
                                AMRLocalization.string("watch.audio.late_night", en: "Late Night DRC", ru: "Ночной режим"),
                                systemImage: "moon.stars.fill"
                            )
                            .font(.system(size: 13))
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { session.isDuckingActive },
                        set: { _ in
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.toggleVoiceDucking() }
                        }
                    )) {
                        Label(
                            AMRLocalization.string("watch.audio.ducking", en: "Duck −80%", ru: "Приглушить −80%"),
                            systemImage: "speaker.wave.1.fill"
                        )
                        .font(.system(size: 13))
                    }

                    Toggle(isOn: Binding(
                        get: { session.stopAfterCurrent },
                        set: { newValue in
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.toggleStopAfterCurrent(newValue) }
                        }
                    )) {
                        Label(
                            AMRLocalization.string("watch.audio.stop_after", en: "Stop After Track", ru: "Стоп после трека"),
                            systemImage: "stop.circle.fill"
                        )
                        .font(.system(size: 13))
                    }
                }

                // Signal Path summary
                Section(AMRLocalization.string("watch.audio.signal_path", en: "Signal Path", ru: "Аудиотракт")) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(status.audioDeviceName
                             ?? session.audioDevices?.currentDevice?.name
                             ?? AMRLocalization.string("signal.system_output", en: "System Output", ru: "Системный выход"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        Text(status.pwaQualityBadgeText)
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        if session.isActiveOutputSDMLink {
                            Text(session.isTrueNativeDSDOutput
                                 ? "SDM-Link · Native 1-bit DSD"
                                 : "SDM-Link · Direct ALSA DMA")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.cyan)
                        }
                    }
                    .padding(.vertical, 2)
                }

                // DSP Presets (when authorized)
                if canSwitchDSP, let presets = session.dspSettings?.presets, !presets.isEmpty {
                    Section(AMRLocalization.string("watch.audio.dsp_presets", en: "DSP Presets", ru: "Пресеты DSP")) {
                        let activeId = session.dspSettings?.activePresetId
                        ForEach(presets) { preset in
                            let eligible = session.canSelectDSPPreset(preset)
                            Button {
                                WKInterfaceDevice.current().play(.click)
                                Task { await session.selectDSPPreset(preset) }
                            } label: {
                                HStack {
                                    Text(preset.isBuiltIn ? preset.name : "★ \(preset.name)")
                                        .font(.system(size: 12.5, weight: preset.id == activeId ? .semibold : .regular))
                                        .lineLimit(1)
                                    Spacer()
                                    if preset.id == activeId {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .disabled(!eligible)
                            .opacity(eligible ? 1.0 : 0.45)
                        }
                    }
                }

                // Server / Companion status
                Section(AMRLocalization.string("watch.server.section", en: "Server", ru: "Сервер")) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.isDemoMode
                             ? AMRLocalization.string("watch.server.demo_title", en: "Demo Mode", ru: "Демо-режим")
                             : (session.activeHostProfile?.displayName ?? AMRLocalization.string("watch.server.default_name", en: "AMR Server", ru: "Сервер AMR")))
                            .font(.system(size: 13, weight: .semibold))
                        if let host = session.activeHostProfile, !session.isDemoMode {
                            Text("\(host.effectiveHost):\(host.port)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        Task { await companionBridge.requestSyncFromPhone(autoConnect: true) }
                    } label: {
                        Label(
                            AMRLocalization.string("watch.server.sync_iphone", en: "Sync with iPhone", ru: "Синхр. с iPhone"),
                            systemImage: "iphone.and.arrow.forward.inward"
                        )
                        .font(.system(size: 12.5))
                    }

                    if !session.isDemoMode {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            Task { await session.reconnectNow() }
                        } label: {
                            Label(
                                AMRLocalization.string("watch.server.reconnect", en: "Reconnect", ru: "Переподключить"),
                                systemImage: "arrow.clockwise"
                            )
                            .font(.system(size: 12.5))
                        }
                    }

                    Button(role: .destructive) {
                        WKInterfaceDevice.current().play(.click)
                        companionBridge.markUserDisconnected()
                        Task {
                            if session.isDemoMode {
                                await session.exitDemoMode()
                            } else {
                                await session.disconnectAndReturnToWelcome()
                            }
                        }
                    } label: {
                        Label(
                            session.isDemoMode
                                ? AMRLocalization.string("watch.server.exit_demo", en: "Exit Demo Mode", ru: "Выйти из демо")
                                : AMRLocalization.string("watch.server.switch", en: "Switch Server", ru: "Сменить сервер"),
                            systemImage: "rectangle.portrait.and.arrow.right"
                        )
                        .font(.system(size: 12.5))
                    }
                }
            }
            .navigationTitle(AMRLocalization.string("watch.tab.audio", en: "Audio", ru: "Аудио"))
        }
    }
}
