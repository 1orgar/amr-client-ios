import AMRKit
import Foundation
import os
import SwiftUI

/// Client-side 60 FPS ballistic & spring-interpolated RTA state holder.
/// Plain reference type (intentionally NOT `@Observable`) so per-frame `Canvas` stepping
/// never invalidates parent SwiftUI layouts or `ScrollView` containers.
/// Protected by `OSAllocatedUnfairLock` so `Canvas` rendering on background threads never races with `@MainActor`.
private final class RTABallisticAnimator: Sendable {
    private struct State: Sendable {
        var targets: [Double] = []
        var current: [Double] = []
        var velocities: [Double] = []
        var raw64Scratch: [Double] = Array(repeating: 0.03, count: 64)
        var lastStepDate: Date?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func updateTargets(_ rawLevels: [Double], style: SpectralRTAView.Style, isPlaying: Bool) {
        state.withLock { s in
            Self.updateTargetsLocked(&s, rawLevels, style: style, isPlaying: isPlaying)
        }
    }

    private static func updateTargetsLocked(_ s: inout State, _ rawLevels: [Double], style: SpectralRTAView.Style, isPlaying: Bool) {
        switch style {
        case .instrument:
            let count = 32
            if s.targets.count != count {
                s.targets = Array(repeating: 0.06, count: count)
            }
            let wasEmpty = s.current.count != count
            if wasEmpty {
                s.current = Array(repeating: 0.06, count: count)
            }
            if !isPlaying || rawLevels.isEmpty {
                for i in 0..<count {
                    s.targets[i] = 0.06
                }
            } else {
                for i in 0..<count {
                    let v = i < rawLevels.count ? rawLevels[i] : 0.04
                    s.targets[i] = max(0.06, min(0.96, v.isFinite ? v : 0.06))
                }
                if wasEmpty {
                    s.current = s.targets
                }
            }

        case .standbyBackdrop:
            let count = 64
            if s.targets.count != count {
                s.targets = Array(repeating: 0.03, count: count)
            }
            if s.velocities.count != count {
                s.velocities = Array(repeating: 0.0, count: count)
            }
            let wasEmpty = s.current.count != count
            if wasEmpty {
                s.current = Array(repeating: 0.03, count: count)
            }

            if !isPlaying || rawLevels.isEmpty {
                for i in 0..<count {
                    s.targets[i] = 0.03
                }
            } else {
                let srcCount = rawLevels.count
                let maxSrcIdx = max(0, srcCount - 1)
                // 1. Cubic Hermite (smoothstep) upsampling 32 -> 64 bands (PWA parity)
                for i in 0..<count {
                    let pos = (Double(i) / Double(count - 1)) * Double(maxSrcIdx)
                    let idx = Int(pos.rounded(.down))
                    let frac = pos - Double(idx)
                    let v0 = rawLevels[min(maxSrcIdx, idx)]
                    let v1 = rawLevels[min(maxSrcIdx, idx + 1)]
                    let safe0 = v0.isFinite ? v0 : 0.03
                    let safe1 = v1.isFinite ? v1 : 0.03
                    let t = frac * frac * (3.0 - 2.0 * frac)
                    s.raw64Scratch[i] = max(0.03, min(0.94, safe0 + (safe1 - safe0) * t))
                }
                // 2. 5-tap organic spatial smoothing [0.05, 0.20, 0.50, 0.20, 0.05]
                for i in 0..<count {
                    let xm2 = s.raw64Scratch[max(0, i - 2)]
                    let xm1 = s.raw64Scratch[max(0, i - 1)]
                    let x0 = s.raw64Scratch[i]
                    let xp1 = s.raw64Scratch[min(count - 1, i + 1)]
                    let xp2 = s.raw64Scratch[min(count - 1, i + 2)]
                    s.targets[i] = xm2 * 0.05 + xm1 * 0.20 + x0 * 0.50 + xp1 * 0.20 + xp2 * 0.05
                }
                if wasEmpty {
                    s.current = s.targets
                }
            }
        }
    }

    func step(at date: Date, style: SpectralRTAView.Style, fallbackLevels: [Double], isPlaying: Bool) -> [Double] {
        state.withLock { s in
            let expectedCount = (style == .standbyBackdrop) ? 64 : 32
            if s.targets.count != expectedCount || s.current.count != expectedCount {
                Self.updateTargetsLocked(&s, fallbackLevels, style: style, isPlaying: isPlaying)
            }

            let dt: Double
            if let prev = s.lastStepDate {
                dt = min(0.05, max(0.004, date.timeIntervalSince(prev)))
            } else {
                dt = 1.0 / 60.0
            }
            s.lastStepDate = date
            let rate = dt * 60.0

            switch style {
            case .instrument:
                for i in 0..<s.current.count {
                    let diff = s.targets[i] - s.current[i]
                    let coeff = diff > 0 ? 0.46 : 0.25
                    let alpha = min(1.0, coeff * rate)
                    s.current[i] += diff * alpha
                }

            case .standbyBackdrop:
                let damping = pow(0.42, rate)
                let velScale = min(1.35, rate)
                for i in 0..<s.current.count {
                    let diff = s.targets[i] - s.current[i]
                    let accel = (diff > 0 ? 0.36 : 0.19) * rate
                    let nextVel = s.velocities[i] * damping + diff * accel
                    s.velocities[i] = nextVel
                    s.current[i] = max(0.025, min(0.95, s.current[i] + nextVel * velScale))
                }
            }

            return s.current
        }
    }
}

/// Precision vDSP FFT Real-Time Analyzer view rendered via 60 FPS ballistic GPU `Canvas`
/// (zero per-bar SwiftUI layout passes or parent invalidations during `ScrollView` scrolling).
public struct SpectralRTAView: View {
    public enum Style: Sendable, Equatable {
        case instrument
        case standbyBackdrop
    }

    public let levels: [Double]
    public let sampleRateHz: Int
    public let isAuthenticHiRes: Bool
    public let isPlaying: Bool
    public let style: Style

    @State private var animator = RTABallisticAnimator()
    @State private var isIdlePaused: Bool = false

    public init(
        levels: [Double],
        sampleRateHz: Int = 192000,
        isAuthenticHiRes: Bool = true,
        isPlaying: Bool = true,
        style: Style = .instrument
    ) {
        self.levels = levels
        self.sampleRateHz = sampleRateHz
        self.isAuthenticHiRes = isAuthenticHiRes
        self.isPlaying = isPlaying
        self.style = style
    }

    private var cutoffIndex: Int {
        sampleRateHz >= 88200 ? 20 : 24
    }

    public var body: some View {
        Group {
            switch style {
            case .instrument:
                instrumentView
            case .standbyBackdrop:
                standbyBackdropView
            }
        }
        .onAppear {
            animator.updateTargets(levels, style: style, isPlaying: isPlaying)
            isIdlePaused = !isPlaying
        }
        .onChange(of: levels) { _, newLevels in
            animator.updateTargets(newLevels, style: style, isPlaying: isPlaying)
        }
        .onChange(of: isPlaying) { _, nowPlaying in
            animator.updateTargets(levels, style: style, isPlaying: nowPlaying)
            if nowPlaying {
                isIdlePaused = false
            }
        }
        .task(id: isPlaying) {
            if !isPlaying {
                // Allow ~0.65s for 60 FPS ballistic release to settle smoothly to baseline before pausing TimelineView.
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled else { return }
                isIdlePaused = true
            } else {
                isIdlePaused = false
            }
        }
    }

    private var instrumentView: some View {
        let curCutoff = cutoffIndex
        let curAuthentic = isAuthenticHiRes
        let fallbackLevels = levels
        let playing = isPlaying

        return VStack(spacing: 6) {
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isIdlePaused)) { timeline in
                    Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: true) { context, size in
                        let smoothed = animator.step(
                            at: timeline.date,
                            style: .instrument,
                            fallbackLevels: fallbackLevels,
                            isPlaying: playing
                        )
                        let bandCount = 32
                        let spacing: CGFloat = 2
                        let totalSpacing = spacing * CGFloat(bandCount - 1)
                        let barWidth = max(2, (size.width - totalSpacing) / CGFloat(bandCount))

                        // Subtle horizontal dB reference lines
                        for frac in [CGFloat(0.33), CGFloat(0.66)] {
                            let y = size.height * frac
                            let lineRect = CGRect(x: 0, y: y, width: size.width, height: 0.6)
                            context.fill(Path(lineRect), with: .color(OLEDTheme.subtleFill))
                        }

                        let subTop = Color(red: 52 / 255, green: 211 / 255, blue: 153 / 255)
                        let subBot = Color(red: 5 / 255, green: 150 / 255, blue: 105 / 255)
                        let ultraTop = Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)
                        let ultraBot = Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)
                        let depTop = Color.white.opacity(0.14)
                        let depBot = Color.white.opacity(0.06)

                        for idx in 0..<bandCount {
                            let val = idx < smoothed.count ? smoothed[idx] : 0.06
                            let clamped = max(0.06, min(0.96, val))
                            let barH = max(3, size.height * CGFloat(clamped))
                            let x = CGFloat(idx) * (barWidth + spacing)
                            let rect = CGRect(x: x, y: size.height - barH, width: barWidth, height: barH)
                            let path = Path(roundedRect: rect, cornerRadius: 1.5)

                            let isAboveCutoff = idx >= curCutoff
                            let isDepleted = isAboveCutoff && (!curAuthentic || clamped < 0.08)
                            let gradient = Gradient(
                                colors: isDepleted
                                    ? [depTop, depBot]
                                    : (isAboveCutoff ? [ultraTop, ultraBot] : [subTop, subBot])
                            )
                            context.fill(
                                path,
                                with: .linearGradient(
                                    gradient,
                                    startPoint: CGPoint(x: x, y: rect.minY),
                                    endPoint: CGPoint(x: x, y: rect.maxY)
                                )
                            )
                        }

                        let markerX = size.width * (CGFloat(curCutoff) / CGFloat(bandCount))
                        var markerPath = Path()
                        markerPath.move(to: CGPoint(x: markerX, y: 0))
                        markerPath.addLine(to: CGPoint(x: markerX, y: size.height))
                        context.stroke(
                            markerPath,
                            with: .color(OLEDTheme.amberWarn.opacity(0.72)),
                            style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                        )
                    }
                }
                .frame(height: 66)

                GeometryReader { geo in
                    let markerX = geo.size.width * (CGFloat(curCutoff) / 32.0)
                    Text(AMRLocalization.string("rta.cd_ceiling", en: "22.05 kHz CD", ru: "22.05 кГц CD"))
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(OLEDTheme.amberWarn)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(OLEDTheme.instrumentChassis.opacity(0.90), in: RoundedRectangle(cornerRadius: 3))
                        .position(x: max(38, markerX - 38), y: 10)
                }
                .frame(height: 20)
                .allowsHitTesting(false)
            }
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
    }

    private var standbyBackdropView: some View {
        let curCutoff64 = cutoffIndex * 2
        let curAuthentic = isAuthenticHiRes
        let fallbackLevels = levels
        let playing = isPlaying

        return TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isIdlePaused)) { timeline in
            Canvas(opaque: false, colorMode: .linear, rendersAsynchronously: true) { context, size in
                let smoothed = animator.step(
                    at: timeline.date,
                    style: .standbyBackdrop,
                    fallbackLevels: fallbackLevels,
                    isPlaying: playing
                )
                let bandCount = 64
                let spacing: CGFloat = 2.5
                let totalSpacing = spacing * CGFloat(bandCount - 1)
                let barWidth = max(1.5, (size.width - totalSpacing) / CGFloat(bandCount))
                let ultraTint = Color(red: 100 / 255, green: 210 / 255, blue: 255 / 255)

                for idx in 0..<bandCount {
                    let val = idx < smoothed.count ? smoothed[idx] : 0.03
                    let clamped = max(0.025, min(0.94, val))
                    let barH = max(3.5, size.height * CGFloat(clamped))
                    let x = CGFloat(idx) * (barWidth + spacing)
                    let rect = CGRect(x: x, y: size.height - barH, width: barWidth, height: barH)
                    let isUltra = idx >= curCutoff64 && curAuthentic
                    let tint = isUltra ? ultraTint : Color.white

                    let bodyPath = Path(roundedRect: rect, cornerRadius: min(2, barWidth * 0.45))
                    context.fill(
                        bodyPath,
                        with: .linearGradient(
                            Gradient(colors: [tint.opacity(isUltra ? 0.30 : 0.24), tint.opacity(0.02)]),
                            startPoint: CGPoint(x: x, y: rect.minY),
                            endPoint: CGPoint(x: x, y: rect.maxY)
                        )
                    )

                    let capRect = CGRect(x: x, y: rect.minY, width: barWidth, height: min(1.6, barH))
                    context.fill(Path(capRect), with: .color(tint.opacity(isUltra ? 0.58 : 0.44)))
                }
            }
        }
        .allowsHitTesting(false)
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
