import AMRKit
import SwiftUI
import UIKit

/// Native UIKit-backed WLED lighting mode menu (`showsMenuAsPrimaryAction = true`) that only rebuilds
/// its `UIMenu` when `normalizedMode` or app language actually changes, preventing SwiftUI parent
/// re-renders (scrubber ticks, RTA frames, 1 Hz player status updates) from resetting menu scroll position.
public struct WLEDModeMenuButton: View, Equatable {
    public enum VisualStyle: Sendable, Equatable {
        case playerCircle
        case desktopPill
        case standbyPill(compact: Bool)
    }

    public let normalizedMode: String
    public let idleSleeping: Bool
    public let style: VisualStyle
    public let onSelectMode: (String) -> Void

    public init(
        normalizedMode: String,
        idleSleeping: Bool,
        style: VisualStyle,
        onSelectMode: @escaping (String) -> Void
    ) {
        self.normalizedMode = normalizedMode
        self.idleSleeping = idleSleeping
        self.style = style
        self.onSelectMode = onSelectMode
    }

    nonisolated public static func == (lhs: WLEDModeMenuButton, rhs: WLEDModeMenuButton) -> Bool {
        lhs.normalizedMode == rhs.normalizedMode
            && lhs.idleSleeping == rhs.idleSleeping
            && lhs.style == rhs.style
    }

    public var body: some View {
        visualBadge
            .overlay {
                NativeWLEDMenuControl(
                    normalizedMode: normalizedMode,
                    onSelectMode: onSelectMode
                )
            }
    }

    @ViewBuilder
    private var visualBadge: some View {
        let isActiveGlow = normalizedMode != "off" && !idleSleeping
        switch style {
        case .playerCircle:
            Image(systemName: normalizedMode == "off" ? "lightbulb.slash" : "lightbulb.led.fill")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(isActiveGlow ? OLEDTheme.brandPink : (idleSleeping ? OLEDTheme.amberWarn : OLEDTheme.secondaryText))
                .frame(width: 32, height: 32)
                .background(OLEDTheme.surfaceCard, in: Circle())
                .overlay(Circle().stroke(OLEDTheme.hairlineBorder, lineWidth: 1))
                .accessibilityHidden(true)

        case .desktopPill:
            HStack(spacing: 6) {
                Circle()
                    .fill(idleSleeping ? OLEDTheme.amberWarn : (isActiveGlow ? OLEDTheme.brandPink : OLEDTheme.tertiaryText))
                    .frame(width: 7, height: 7)
                Text(verbatim: "WLED DDP")
                    .font(.system(size: 12, weight: .semibold))
                    .singleLineNoWrap(fixedHorizontal: true)
            }
            .foregroundStyle(OLEDTheme.primaryText)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Color.white.opacity(0.08), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
            .accessibilityHidden(true)

        case .standbyPill(let compact):
            HStack(spacing: 6) {
                Circle()
                    .fill(idleSleeping ? OLEDTheme.amberWarn : (isActiveGlow ? OLEDTheme.brandPink : OLEDTheme.tertiaryText))
                    .frame(width: compact ? 6 : 7, height: compact ? 6 : 7)
                Text(verbatim: "WLED")
                    .font(.system(size: compact ? 11 : 12, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 10 : 12)
            .frame(height: compact ? 30 : 38)
            .background(Color(red: 26 / 255, green: 26 / 255, blue: 36 / 255).opacity(0.86), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
            .accessibilityHidden(true)
        }
    }
}

private struct NativeWLEDMenuControl: UIViewRepresentable {
    let normalizedMode: String
    let onSelectMode: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelectMode: onSelectMode)
    }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.backgroundColor = .clear
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = AMRLocalization.string("wled.menu_a11y", en: "WLED Ambilight", ru: "Подсветка WLED")
        let signature = "\(normalizedMode)|\(AMRLocalization.currentLocale.identifier)"
        context.coordinator.lastMenuSignature = signature
        button.menu = context.coordinator.buildMenu(normalizedMode: normalizedMode)
        return button
    }

    func updateUIView(_ uiView: UIButton, context: Context) {
        context.coordinator.onSelectMode = onSelectMode
        let signature = "\(normalizedMode)|\(AMRLocalization.currentLocale.identifier)"
        if context.coordinator.lastMenuSignature != signature {
            context.coordinator.lastMenuSignature = signature
            uiView.menu = context.coordinator.buildMenu(normalizedMode: normalizedMode)
        }
        uiView.accessibilityLabel = AMRLocalization.string("wled.menu_a11y", en: "WLED Ambilight", ru: "Подсветка WLED")
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIButton, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height,
              width.isFinite, height.isFinite else {
            return nil
        }
        return CGSize(width: width, height: height)
    }

    @MainActor
    final class Coordinator {
        var onSelectMode: (String) -> Void
        var lastMenuSignature: String = ""

        init(onSelectMode: @escaping (String) -> Void) {
            self.onSelectMode = onSelectMode
        }

        func buildMenu(normalizedMode: String) -> UIMenu {
            let actions: [UIAction] = WLEDMode.allCases.map { mode in
                UIAction(
                    title: mode.localizedTitle,
                    state: mode.rawValue == normalizedMode ? .on : .off
                ) { [weak self] _ in
                    HapticsManager.selection()
                    self?.onSelectMode(mode.rawValue)
                }
            }
            return UIMenu(
                title: AMRLocalization.string("wled.mode_section", en: "WLED DDP Lighting Mode", ru: "Режим подсветки WLED DDP"),
                children: actions
            )
        }
    }
}
