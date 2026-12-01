import AMRKit
import SwiftUI

/// Precision vDSP FFT Real-Time Analyzer view matching AMRMac's Signal Path Instrument
/// and subtle monochrome StandBy / TV backdrop spectrometer on Pure OLED Dark.
public struct SpectralRTAView: View {
    public enum Style {
        case instrument
        case standbyBackdrop
    }

    public let levels: [Double]
    public let sampleRateHz: Int
    public let isAuthenticHiRes: Bool
    public let style: Style

    public init(
        levels: [Double],
        sampleRateHz: Int = 192000,
        isAuthenticHiRes: Bool = true,
        style: Style = .instrument
    ) {
        self.levels = levels
        self.sampleRateHz = sampleRateHz
        self.isAuthenticHiRes = isAuthenticHiRes
        self.style = style
    }

    private var bands: [Double] {
        let padded = levels.isEmpty ? Array(repeating: 0.04, count: 32) : levels
        if padded.count >= 32 {
            return Array(padded.prefix(32))
        }
        return padded + Array(repeating: 0.04, count: 32 - padded.count)
    }

    private var cutoffIndex: Int {
        sampleRateHz >= 88200 ? 20 : 24
    }

    public var body: some View {
        switch style {
        case .instrument:
            instrumentView
        case .standbyBackdrop:
            standbyBackdropView
        }
    }

    private var instrumentView: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let barSpacing: CGFloat = 2
                let count = CGFloat(bands.count)
                let cutoffFraction = CGFloat(cutoffIndex) / count

                ZStack(alignment: .bottomLeading) {
                    VStack(spacing: 0) {
                        Spacer()
                        Rectangle().fill(OLEDTheme.subtleFill).frame(height: 0.6)
                        Spacer()
                        Rectangle().fill(OLEDTheme.subtleFill).frame(height: 0.6)
                        Spacer()
                    }

                    HStack(alignment: .bottom, spacing: barSpacing) {
                        ForEach(Array(bands.enumerated()), id: \.offset) { idx, level in
                            let clamped = max(0.06, min(0.96, level))
                            let isAboveCutoff = idx >= cutoffIndex
                            let isDepleted = isAboveCutoff && (!isAuthenticHiRes || clamped < 0.08)

                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(barGradient(isAboveCutoff: isAboveCutoff, isDepleted: isDepleted))
                                .frame(maxWidth: .infinity)
                                .frame(height: max(3, geo.size.height * CGFloat(clamped)))
                        }
                    }

                    let markerX = geo.size.width * cutoffFraction
                    Path { path in
                        path.move(to: CGPoint(x: markerX, y: 0))
                        path.addLine(to: CGPoint(x: markerX, y: geo.size.height))
                    }
                    .stroke(OLEDTheme.amberWarn.opacity(0.72), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    Text(AMRLocalization.string("rta.cd_ceiling", en: "22.05 kHz CD", ru: "22.05 кГц CD"))
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(OLEDTheme.amberWarn)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(OLEDTheme.instrumentChassis.opacity(0.90), in: RoundedRectangle(cornerRadius: 3))
                        .position(x: max(38, markerX - 38), y: 10)
                }
            }
            .frame(height: 66)
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 4)
            .background(OLEDTheme.instrumentChassis)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(OLEDTheme.instrumentBorder, lineWidth: 1)
            )

            HStack {
                Text(AMRLocalization.string("rta.freq.20hz", en: "20 Hz", ru: "20 Гц"))
                Spacer()
                Text(AMRLocalization.string("rta.freq.1khz", en: "1 kHz", ru: "1 кГц"))
                Spacer()
                Text(AMRLocalization.string("rta.freq.10khz", en: "10 kHz", ru: "10 кГц"))
                Spacer()
                Text(AMRLocalization.string("rta.freq.22khz", en: "22.05 kHz", ru: "22.05 кГц"))
                Spacer()
                Text(
                    AMRLocalization.format(
                        "rta.freq.nyquist",
                        en: "%d kHz",
                        ru: "%d кГц",
                        Int((Double(sampleRateHz) / 2000.0).rounded())
                    )
                )
            }
            .font(.system(size: 9.5, design: .monospaced))
            .foregroundStyle(OLEDTheme.secondaryText)
        }
        .animation(.linear(duration: 0.08), value: levels)
    }

    private var standbyBackdropView: some View {
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(bands.enumerated()), id: \.offset) { idx, level in
                    let clamped = max(0.03, min(0.92, level))
                    let isUltra = idx >= cutoffIndex && isAuthenticHiRes
                    let tint = isUltra ? Color(red: 100 / 255, green: 210 / 255, blue: 255 / 255) : Color.white

                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(tint.opacity(isUltra ? 0.55 : 0.42))
                            .frame(height: 1.5)
                        LinearGradient(
                            colors: [tint.opacity(isUltra ? 0.28 : 0.22), tint.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: max(4, geo.size.height * CGFloat(clamped)))
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .allowsHitTesting(false)
        .animation(.linear(duration: 0.08), value: levels)
    }

    private func barGradient(isAboveCutoff: Bool, isDepleted: Bool) -> LinearGradient {
        if isDepleted {
            return LinearGradient(
                colors: [Color.white.opacity(0.14), Color.white.opacity(0.06)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        if isAboveCutoff {
            let top = Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)
            let bottom = Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
            return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
        }
        let top = Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
        let bottom = Color(red: 5 / 255, green: 150 / 255, blue: 105 / 255)
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }
}

private struct ObserveSpectralRTAModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var consumerId = UUID()
    let session: AMRSessionStore

    func body(content: Content) -> some View {
        content
            .onAppear {
                session.setRTAConsumerActive(id: consumerId, active: scenePhase == .active)
            }
            .onDisappear {
                session.setRTAConsumerActive(id: consumerId, active: false)
            }
            .onChange(of: scenePhase) { _, newPhase in
                session.setRTAConsumerActive(id: consumerId, active: newPhase == .active)
            }
    }
}

public extension View {
    /// Activates live `get_spectral_rta` polling on `AMRSessionStore` strictly while this view is visible and active.
    func amrObserveSpectralRTA(session: AMRSessionStore) -> some View {
        modifier(ObserveSpectralRTAModifier(session: session))
    }
}
