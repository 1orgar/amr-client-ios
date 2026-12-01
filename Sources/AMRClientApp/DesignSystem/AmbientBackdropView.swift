import SwiftUI

/// Pure `#000000` OLED harmonic backdrop driven by AI-extracted cover `ambient_rgb` zones.
public struct AmbientBackdropView: View {
    public enum Style {
        case strictCanvas
        case minimalHeader
        case playerGlow
        case tvAtmospheric
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    public let ambientRGB: [[Int]]
    public var style: Style
    public var intensity: Double

    public init(ambientRGB: [[Int]] = [], style: Style = .minimalHeader, intensity: Double = 0.24) {
        self.ambientRGB = ambientRGB
        self.style = style
        self.intensity = intensity
    }

    public var body: some View {
        let colors = OLEDTheme.ambientColors(from: ambientRGB)
        let primary = colors[0]
        let secondary = colors[1]
        let tertiary = colors[2]
        let quaternary = colors[3]

        let dx: Double = (drift && !reduceMotion) ? 0.06 : -0.04
        let dy: Double = (drift && !reduceMotion) ? 0.05 : -0.04

        ZStack {
            if style == .tvAtmospheric {
                Color(red: 4 / 255, green: 4 / 255, blue: 6 / 255)
            } else {
                OLEDTheme.pureBlack
            }

            switch style {
            case .strictCanvas:
                EmptyView()

            case .minimalHeader:
                RadialGradient(
                    colors: [primary.opacity(min(0.46, intensity * 1.45)), .clear],
                    center: UnitPoint(x: 0.14 + dx * 0.5, y: 0.09 + dy * 0.4),
                    startRadius: 12,
                    endRadius: 380
                )
                RadialGradient(
                    colors: [secondary.opacity(min(0.36, intensity * 1.15)), .clear],
                    center: UnitPoint(x: 0.86 - dx * 0.5, y: 0.18 - dy * 0.3),
                    startRadius: 12,
                    endRadius: 360
                )
                RadialGradient(
                    colors: [tertiary.opacity(min(0.24, intensity * 0.82)), .clear],
                    center: UnitPoint(x: 0.48 + dy * 0.5, y: 0.46),
                    startRadius: 20,
                    endRadius: 420
                )
                LinearGradient(
                    colors: [.clear, OLEDTheme.pureBlack.opacity(0.62), OLEDTheme.pureBlack.opacity(0.96)],
                    startPoint: UnitPoint(x: 0.5, y: 0.28),
                    endPoint: .bottom
                )

            case .playerGlow:
                RadialGradient(
                    colors: [primary.opacity(0.42), .clear],
                    center: UnitPoint(x: 0.18 + dx, y: 0.18 + dy),
                    startRadius: 16,
                    endRadius: 360
                )
                RadialGradient(
                    colors: [secondary.opacity(0.34), .clear],
                    center: UnitPoint(x: 0.84 - dx, y: 0.34 - dy),
                    startRadius: 16,
                    endRadius: 340
                )
                RadialGradient(
                    colors: [tertiary.opacity(0.26), .clear],
                    center: UnitPoint(x: 0.32 - dy, y: 0.72 + dx),
                    startRadius: 18,
                    endRadius: 360
                )
                RadialGradient(
                    colors: [quaternary.opacity(0.22), .clear],
                    center: UnitPoint(x: 0.76 + dy, y: 0.80 - dx),
                    startRadius: 18,
                    endRadius: 340
                )
                LinearGradient(
                    colors: [Color.black.opacity(0.18), Color.black.opacity(0.45)],
                    startPoint: .top,
                    endPoint: .bottom
                )

            case .tvAtmospheric:
                RadialGradient(
                    colors: [primary.opacity(0.42), .clear],
                    center: UnitPoint(x: 0.22 + dx, y: 0.46 + dy),
                    startRadius: 24,
                    endRadius: 460
                )
                RadialGradient(
                    colors: [secondary.opacity(0.32), .clear],
                    center: UnitPoint(x: 0.78 - dx, y: 0.30 - dy),
                    startRadius: 24,
                    endRadius: 420
                )
                RadialGradient(
                    colors: [tertiary.opacity(0.25), .clear],
                    center: UnitPoint(x: 0.56 + dy, y: 0.82 - dx),
                    startRadius: 24,
                    endRadius: 420
                )
                RadialGradient(
                    colors: [quaternary.opacity(0.20), .clear],
                    center: UnitPoint(x: 0.14 - dy, y: 0.18 + dx),
                    startRadius: 20,
                    endRadius: 360
                )
                RadialGradient(
                    colors: [.clear, Color.black.opacity(0.68)],
                    center: .center,
                    startRadius: 140,
                    endRadius: 580
                )
            }
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion, style == .playerGlow || style == .tvAtmospheric else { return }
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
        .animation(.easeInOut(duration: 0.9), value: ambientRGB)
    }
}
