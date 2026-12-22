import AMRKit
import SwiftUI

/// Strict pure-OLED dark studio design tokens aligned with AMRMac Desktop/Web.
public enum OLEDTheme {
    // Core OLED Surfaces
    public static let canvasBackground = Color.black
    public static let pureBlack = Color.black
    public static let surfaceBase = Color(red: 14 / 255, green: 14 / 255, blue: 14 / 255)
    public static let surfaceCard = Color(red: 20 / 255, green: 20 / 255, blue: 24 / 255)
    public static let surfaceElevated = Color(red: 28 / 255, green: 28 / 255, blue: 32 / 255)
    public static let instrumentChassis = Color(red: 10 / 255, green: 10 / 255, blue: 13 / 255)
    public static let instrumentBorder = Color(red: 31 / 255, green: 31 / 255, blue: 38 / 255)

    // Hairline Borders
    public static let hairlineBorder = Color(red: 38 / 255, green: 38 / 255, blue: 40 / 255)
    public static let borderBright = Color(red: 56 / 255, green: 56 / 255, blue: 58 / 255)
    public static let artworkStroke = Color.white.opacity(0.10)

    // Contrast-Verified Telemetry Colors on Pure OLED
    public static let emerald = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
    public static let cyanICE = Color(red: 100 / 255, green: 210 / 255, blue: 255 / 255)
    public static let amberWarn = Color(red: 255 / 255, green: 159 / 255, blue: 10 / 255)
    public static let crimsonLive = Color(red: 255 / 255, green: 69 / 255, blue: 98 / 255)
    public static let violetDSP = Color(red: 192 / 255, green: 132 / 255, blue: 252 / 255)

    // Asset Compatibility Tokens
    public static let elevatedSurface = surfaceCard
    public static let brandPink = Color("BrandPink")
    public static let brandPurple = Color("BrandPurple")
    public static let brandCyan = cyanICE
    public static let brandGold = amberWarn
    public static let liveBadge = crimsonLive

    // Studio Typography & Fills
    public static let primaryText = Color.white
    public static let secondaryText = Color(red: 158 / 255, green: 158 / 255, blue: 163 / 255)
    public static let tertiaryText = Color(red: 92 / 255, green: 92 / 255, blue: 96 / 255)
    public static let hairlineStroke = hairlineBorder
    public static let subtleFill = Color.white.opacity(0.05)

    public static let brandGradient = LinearGradient(
        colors: [crimsonLive, brandPink],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static func ambientColors(from rgbMatrix: [[Int]]) -> [Color] {
        let converted: [Color] = rgbMatrix.compactMap { entry in
            guard entry.count >= 3 else { return nil }
            let rf = Double(max(0, min(255, entry[0]))) / 255.0
            let gf = Double(max(0, min(255, entry[1]))) / 255.0
            let bf = Double(max(0, min(255, entry[2]))) / 255.0

            // Subtle chromatic & luminance lift so even dark album covers glow cleanly on OLED
            let maxC = max(rf, gf, bf)
            let minC = min(rf, gf, bf)
            let avg = (rf + gf + bf) / 3.0
            let satBoost = (maxC - minC) > 0.06 ? 1.24 : 1.08
            var r = max(0, min(1, avg + (rf - avg) * satBoost))
            var g = max(0, min(1, avg + (gf - avg) * satBoost))
            var b = max(0, min(1, avg + (bf - avg) * satBoost))

            let peak = max(r, g, b)
            if peak < 0.36 && peak > 0.02 {
                let scale = 0.36 / peak
                r = min(1, r * scale)
                g = min(1, g * scale)
                b = min(1, b * scale)
            }
            return Color(red: r, green: g, blue: b)
        }

        let fallback: [Color] = [
            crimsonLive,
            Color(red: 28 / 255, green: 140 / 255, blue: 220 / 255),
            brandPurple,
            Color(red: 24 / 255, green: 92 / 255, blue: 120 / 255)
        ]

        if converted.isEmpty {
            return fallback
        }

        var result = Array(converted.prefix(4))
        while result.count < 4 {
            let base = result[result.count - 1]
            result.append(result.count == 1 ? Color(red: 28 / 255, green: 140 / 255, blue: 220 / 255) : base.opacity(0.85))
        }
        return result
    }
}

private struct AMRBottomDockInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private struct AMRTabVisibleKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

public extension EnvironmentValues {
    /// Measured height of the floating bottom tab dock in portrait iPhone/iPad shell (0 in sheets & split view).
    var amrBottomDockInset: CGFloat {
        get { self[AMRBottomDockInsetKey.self] }
        set { self[AMRBottomDockInsetKey.self] = newValue }
    }

    /// Indicates whether the enclosing tab layer is currently visible to the user.
    var amrIsTabVisible: Bool {
        get { self[AMRTabVisibleKey.self] }
        set { self[AMRTabVisibleKey.self] = newValue }
    }
}

private struct AMRTabBarScrollClearanceModifier: ViewModifier {
    @Environment(\.amrBottomDockInset) private var bottomDockInset
    let extra: CGFloat

    func body(content: Content) -> some View {
        let margin = bottomDockInset > 0 ? bottomDockInset + extra : 0
        content
            .contentMargins(.bottom, margin, for: .scrollContent)
            .contentMargins(.bottom, margin, for: .scrollIndicators)
    }
}

private struct AMRModalToastOverlayModifier: ViewModifier {
    @Bindable var session: AMRSessionStore

    func body(content: Content) -> some View {
        content
            .environment(\.amrBottomDockInset, 0)
            .overlay(alignment: .top) {
                if let message = session.toastMessage ?? session.bannerError {
                    let isError = session.bannerError != nil && session.toastMessage == nil
                    HStack(spacing: 8) {
                        Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isError ? OLEDTheme.amberWarn : OLEDTheme.emerald)
                        Text(message)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(OLEDTheme.primaryText)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(OLEDTheme.surfaceElevated.opacity(0.96), in: Capsule())
                    .overlay(Capsule().stroke(OLEDTheme.borderBright, lineWidth: 1))
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
                    .padding(.top, 10)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(999)
                    .task(id: message) {
                        try? await Task.sleep(for: .seconds(2.6))
                        guard !Task.isCancelled else { return }
                        if session.toastMessage == message { session.toastMessage = nil }
                        if session.bannerError == message { session.bannerError = nil }
                    }
                }
            }
            .animation(.easeInOut(duration: 0.22), value: session.toastMessage ?? session.bannerError)
    }
}

/// Compact OLED slider with a small circular thumb (replacing oversized system glass capsules).
public struct AMRSlimSlider: View {
    @Environment(\.amrIsTabVisible) private var isTabVisible
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public var fillTint: Color
    public var trackTint: Color
    public var thumbDiameter: CGFloat
    public var activeThumbDiameter: CGFloat
    public var isIndeterminateLoading: Bool
    public var onEditingChanged: (Bool) -> Void
    public var onEditingCancelled: (() -> Void)?

    @State private var isDragging = false
    @GestureState private var isTouchActive = false

    public init(
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        fillTint: Color = OLEDTheme.primaryText,
        trackTint: Color = OLEDTheme.hairlineBorder,
        thumbDiameter: CGFloat = 12.6,
        activeThumbDiameter: CGFloat = 16.8,
        isIndeterminateLoading: Bool = false,
        onEditingChanged: @escaping (Bool) -> Void = { _ in },
        onEditingCancelled: (() -> Void)? = nil
    ) {
        self._value = value
        self.range = range
        self.fillTint = fillTint
        self.trackTint = trackTint
        self.thumbDiameter = thumbDiameter
        self.activeThumbDiameter = activeThumbDiameter
        self.isIndeterminateLoading = isIndeterminateLoading
        self.onEditingChanged = onEditingChanged
        self.onEditingCancelled = onEditingCancelled
    }

    private var normalizedFraction: CGFloat {
        let span = max(0.0001, range.upperBound - range.lowerBound)
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        return CGFloat((clamped - range.lowerBound) / span)
    }

    public var body: some View {
        let currentThumb = isDragging ? activeThumbDiameter : thumbDiameter
        let trackHeight: CGFloat = isDragging ? 6 : 4

        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let travel = max(1, width - currentThumb)
            let thumbX = travel * normalizedFraction
            let fillWidth = min(width, max(trackHeight, thumbX + currentThumb * 0.5))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(isIndeterminateLoading ? Color.white.opacity(0.14) : trackTint)
                    .frame(height: trackHeight)
                    .overlay {
                        if isIndeterminateLoading {
                            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isTabVisible)) { ctx in
                                let phase = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                                let barW = width * 0.42
                                let offsetX = -barW * 1.1 + (width + barW * 1.6) * CGFloat(phase)
                                LinearGradient(
                                    colors: [.clear, .white.opacity(0.92), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: barW, height: trackHeight)
                                .offset(x: offsetX - width * 0.5 + barW * 0.5)
                            }
                            .clipShape(Capsule())
                        }
                    }

                if !isIndeterminateLoading {
                    Capsule()
                        .fill(fillTint)
                        .frame(width: fillWidth, height: trackHeight)

                    Circle()
                        .fill(OLEDTheme.primaryText)
                        .frame(width: currentThumb, height: currentThumb)
                        .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
                        .offset(x: thumbX)
                }
            }
            .frame(height: 34)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.14), value: isDragging)
            .highPriorityGesture(
                DragGesture(minimumDistance: 3)
                    .updating($isTouchActive) { _, active, _ in
                        active = true
                    }
                    .onChanged { gesture in
                        if !isDragging {
                            isDragging = true
                            onEditingChanged(true)
                        }
                        let ratio = min(1, max(0, Double(gesture.location.x / width)))
                        let next = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                        value = next
                    }
                    .onEnded { gesture in
                        let ratio = min(1, max(0, Double(gesture.location.x / width)))
                        let finalValue = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                        value = finalValue
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
            .onChange(of: isTouchActive) { _, active in
                if !active && isDragging {
                    isDragging = false
                    if let onEditingCancelled {
                        onEditingCancelled()
                    } else {
                        onEditingChanged(false)
                    }
                }
            }
            .onDisappear {
                if isDragging {
                    isDragging = false
                    if let onEditingCancelled {
                        onEditingCancelled()
                    } else {
                        onEditingChanged(false)
                    }
                }
            }
        }
        .frame(height: 34)
        .accessibilityElement(children: .ignore)
        .accessibilityAdjustableAction { direction in
            let step = max(0.01, (range.upperBound - range.lowerBound) * 0.05)
            onEditingChanged(true)
            switch direction {
            case .increment:
                value = min(range.upperBound, value + step)
            case .decrement:
                value = max(range.lowerBound, value - step)
            @unknown default:
                break
            }
            onEditingChanged(false)
        }
    }
}

public extension View {
    /// Prevents multi-line wrapping and mid-word hyphenation on interactive buttons, pills, and compact badges.
    func singleLineNoWrap(scaleFactor: CGFloat = 0.82, fixedHorizontal: Bool = false) -> some View {
        self
            .lineLimit(1)
            .minimumScaleFactor(scaleFactor)
            .allowsTightening(true)
            .fixedSize(horizontal: fixedHorizontal, vertical: false)
    }

    /// Reserves bottom scroll content inset equal to the floating bottom tab dock height when active.
    func amrTabBarScrollClearance(extra: CGFloat = 12) -> some View {
        modifier(AMRTabBarScrollClearanceModifier(extra: extra))
    }

    /// Resets bottom tab-bar scroll inset inside modal sheets and displays top toast/error banners above the sheet.
    func amrModalToastOverlay(session: AMRSessionStore) -> some View {
        modifier(AMRModalToastOverlayModifier(session: session))
    }
}
