import AMRKit
import SwiftUI

/// OLED Liquid Glass Sleep Timer sheet supporting countdowns (15/30/45/60 min),
/// End of Track, End of Album, gentle 30-second volume fade-out, and optional
/// external TCP amplifier auto-Standby on completion.
public struct SleepTimerSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: AMRSessionStore

    private let minutePresets = [15, 30, 45, 60]

    public init(session: AMRSessionStore) {
        self.session = session
    }

    private var activeSummaryText: String? {
        switch session.sleepTimerMode {
        case .off:
            return nil
        case .countdown(_, _):
            let sec = max(0, session.sleepTimerRemainingSec ?? 0)
            let h = sec / 3600
            let m = (sec % 3600) / 60
            let s = sec % 60
            return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        case .endOfTrack:
            return AMRLocalization.string("sleep.mode.track", en: "End of Current Track", ru: "После текущего трека")
        case .endOfAlbum:
            return AMRLocalization.string("sleep.mode.album", en: "End of Current Album", ru: "После текущего альбома")
        }
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let summary = activeSummaryText {
                        activeStatusBanner(summary: summary)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(AMRLocalization.string("sleep.presets.header", en: "TIMER DURATION", ru: "ДЛИТЕЛЬНОСТЬ ТАЙМЕРА"))
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OLEDTheme.secondaryText)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(minutePresets, id: \.self) { mins in
                                let isSelected: Bool = {
                                    if case .countdown(_, let orig) = session.sleepTimerMode {
                                        return orig == mins
                                    }
                                    return false
                                }()
                                Button {
                                    HapticsManager.transportAction()
                                    session.startSleepTimer(minutes: mins)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "timer")
                                            .font(.subheadline.weight(.semibold))
                                        Text(AMRLocalization.format("sleep.min_option", en: "%d min", ru: "%d мин", mins))
                                            .font(.subheadline.weight(.bold))
                                    }
                                    .foregroundStyle(isSelected ? Color.black : OLEDTheme.primaryText)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                                    .background(
                                        isSelected ? OLEDTheme.amberWarn : OLEDTheme.surfaceCard,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(isSelected ? OLEDTheme.amberWarn : OLEDTheme.hairlineBorder, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        VStack(spacing: 0) {
                            modeOptionRow(
                                icon: "stop.circle.fill",
                                tint: OLEDTheme.amberWarn,
                                title: AMRLocalization.string("sleep.mode.track", en: "End of Current Track", ru: "После текущего трека"),
                                subtitle: AMRLocalization.string("sleep.mode.track_sub", en: "Arms Mac server Stop After Current Track", ru: "Активирует «Стоп после трека» на сервере Mac"),
                                isSelected: session.sleepTimerMode == .endOfTrack
                            ) {
                                HapticsManager.transportAction()
                                Task { await session.startSleepTimerEndOfTrack() }
                            }

                            Divider().background(OLEDTheme.hairlineBorder)

                            modeOptionRow(
                                icon: "square.stack.fill",
                                tint: OLEDTheme.cyanICE,
                                title: AMRLocalization.string("sleep.mode.album", en: "End of Current Album", ru: "После текущего альбома"),
                                subtitle: session.playerStatus.track?.album.isEmpty == false
                                    ? session.playerStatus.track!.album
                                    : AMRLocalization.string("sleep.mode.album_sub", en: "Stops automatically when the album finishes", ru: "Остановит воспроизведение по окончании альбома"),
                                isSelected: {
                                    if case .endOfAlbum = session.sleepTimerMode { return true }
                                    return false
                                }()
                            ) {
                                HapticsManager.transportAction()
                                session.startSleepTimerEndOfAlbum()
                            }
                        }
                        .background(OLEDTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(OLEDTheme.hairlineBorder, lineWidth: 1)
                        )
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(AMRLocalization.string("sleep.options.header", en: "FINISHING BEHAVIOR", ru: "ПРИ ЗАВЕРШЕНИИ"))
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(OLEDTheme.secondaryText)

                        VStack(spacing: 12) {
                            Toggle(isOn: $session.sleepTimerFadeOutEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(AMRLocalization.string("sleep.opt.fade", en: "Gentle 30s Volume Fade-Out", ru: "Плавное затухание громкости (30 с)"))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(OLEDTheme.primaryText)
                                    Text(AMRLocalization.string("sleep.opt.fade_sub", en: "Smoothly lowers volume before pausing, then restores level", ru: "Плавно снижает громкость перед паузой и восстанавливает уровень"))
                                        .font(.caption)
                                        .foregroundStyle(OLEDTheme.secondaryText)
                                }
                            }
                            .tint(OLEDTheme.emerald)

                            if session.playerStatus.isExternalAmpActive {
                                Divider().background(OLEDTheme.hairlineBorder)
                                Toggle(isOn: $session.sleepTimerAmpStandbyEnabled) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(AMRLocalization.string("sleep.opt.amp_standby", en: "Put External Amplifier in Standby", ru: "Перевести усилитель в Standby"))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(OLEDTheme.primaryText)
                                        Text(AMRLocalization.string("sleep.opt.amp_standby_sub", en: "Powers off your TCP amplifier right after playback stops", ru: "Отключает внешний TCP-усилитель после остановки музыки"))
                                            .font(.caption)
                                            .foregroundStyle(OLEDTheme.secondaryText)
                                    }
                                }
                                .tint(OLEDTheme.amberWarn)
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
                .padding(16)
            }
            .background(OLEDTheme.canvasBackground.ignoresSafeArea())
            .navigationTitle(AMRLocalization.string("sleep.title", en: "Sleep Timer", ru: "Таймер сна"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(AMRLocalization.string("common.done", en: "Done", ru: "Готово")) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .amrModalToastOverlay(session: session)
    }

    private func activeStatusBanner(summary: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "moon.zzz.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(OLEDTheme.amberWarn)

            VStack(alignment: .leading, spacing: 2) {
                Text(AMRLocalization.string("sleep.active_label", en: "SLEEP TIMER ACTIVE", ru: "ТАЙМЕР СНА АКТИВЕН"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(OLEDTheme.amberWarn)
                Text(summary)
                    .font(.title3.weight(.bold).monospacedDigit())
                    .foregroundStyle(OLEDTheme.primaryText)
            }

            Spacer()

            Button(role: .destructive) {
                HapticsManager.tap()
                session.cancelSleepTimer()
            } label: {
                Text(AMRLocalization.string("common.cancel", en: "Cancel", ru: "Отмена"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(OLEDTheme.crimsonLive)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(OLEDTheme.crimsonLive.opacity(0.16), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(OLEDTheme.amberWarn.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(OLEDTheme.amberWarn.opacity(0.38), lineWidth: 1)
        )
    }

    private func modeOptionRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OLEDTheme.primaryText)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(OLEDTheme.secondaryText)
                        .lineLimit(1)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.body.weight(.bold))
                        .foregroundStyle(tint)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
