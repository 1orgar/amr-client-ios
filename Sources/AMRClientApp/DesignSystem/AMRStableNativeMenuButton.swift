import SwiftUI
import UIKit

/// Value-equatable declarative descriptor for `AMRStableNativeMenuButton`.
/// Because `UIButton.menu` is only rebuilt when `[AMRStableMenuNode]` actually changes
/// (and deferred if the menu is currently open), live SwiftUI parent re-renders
/// (20 Hz FFT/RTA updates, 1 Hz player status ticks, scrubber clocks) NEVER cause
/// the native iOS menu popup to flicker, reset scroll position, or swallow taps.
public enum AMRStableMenuNode: Equatable, Sendable {
    case item(
        id: String,
        title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        isSelected: Bool = false,
        isDisabled: Bool = false,
        isDestructive: Bool = false
    )
    case section(title: String = "", children: [AMRStableMenuNode])
    case submenu(title: String, systemImage: String? = nil, children: [AMRStableMenuNode])
}

/// Native UIKit-backed menu button (`showsMenuAsPrimaryAction = true`) immune to
/// high-frequency SwiftUI re-render flicker during live FFT/RTA and playback updates.
public struct AMRStableNativeMenuButton<Label: View>: View {
    public let nodes: [AMRStableMenuNode]
    public let menuTitle: String
    public let accessibilityLabel: String
    public let isDisabled: Bool
    public let onSelect: (String) -> Void
    public let onPresentationChanged: ((Bool) -> Void)?
    @ViewBuilder public let label: () -> Label

    public init(
        nodes: [AMRStableMenuNode],
        menuTitle: String = "",
        accessibilityLabel: String = "",
        isDisabled: Bool = false,
        onPresentationChanged: ((Bool) -> Void)? = nil,
        onSelect: @escaping (String) -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.nodes = nodes
        self.menuTitle = menuTitle
        self.accessibilityLabel = accessibilityLabel
        self.isDisabled = isDisabled
        self.onPresentationChanged = onPresentationChanged
        self.onSelect = onSelect
        self.label = label
    }

    public var body: some View {
        label()
            .accessibilityHidden(true)
            .overlay {
                StableNativeMenuRepresentable(
                    nodes: nodes,
                    menuTitle: menuTitle,
                    accessibilityLabel: accessibilityLabel,
                    isDisabled: isDisabled,
                    onPresentationChanged: onPresentationChanged,
                    onSelect: onSelect
                )
            }
    }
}

private struct StableNativeMenuRepresentable: UIViewRepresentable {
    let nodes: [AMRStableMenuNode]
    let menuTitle: String
    let accessibilityLabel: String
    let isDisabled: Bool
    let onPresentationChanged: ((Bool) -> Void)?
    let onSelect: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect, onPresentationChanged: onPresentationChanged)
    }

    func makeUIView(context: Context) -> StableMenuUIButton {
        let button = StableMenuUIButton(type: .system)
        button.backgroundColor = .clear
        button.showsMenuAsPrimaryAction = true
        button.isEnabled = !isDisabled
        if !accessibilityLabel.isEmpty {
            button.accessibilityLabel = accessibilityLabel
        }
        button.onPresentationChanged = { [weak coordinator = context.coordinator] isOpen in
            coordinator?.onPresentationChanged?(isOpen)
        }
        let built = context.coordinator.buildMenu(title: menuTitle, nodes: nodes)
        button.applyMenuIfNeeded(built, signature: nodes, title: menuTitle)
        return button
    }

    func updateUIView(_ uiView: StableMenuUIButton, context: Context) {
        context.coordinator.onSelect = onSelect
        context.coordinator.onPresentationChanged = onPresentationChanged
        uiView.isEnabled = !isDisabled
        if !accessibilityLabel.isEmpty, uiView.accessibilityLabel != accessibilityLabel {
            uiView.accessibilityLabel = accessibilityLabel
        }
        if uiView.needsMenuRebuild(signature: nodes, title: menuTitle) {
            let built = context.coordinator.buildMenu(title: menuTitle, nodes: nodes)
            uiView.applyMenuIfNeeded(built, signature: nodes, title: menuTitle)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StableMenuUIButton, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height,
              width.isFinite, height.isFinite else {
            return nil
        }
        return CGSize(width: width, height: height)
    }

    @MainActor
    final class Coordinator {
        var onSelect: (String) -> Void
        var onPresentationChanged: ((Bool) -> Void)?

        init(onSelect: @escaping (String) -> Void, onPresentationChanged: ((Bool) -> Void)?) {
            self.onSelect = onSelect
            self.onPresentationChanged = onPresentationChanged
        }

        func buildMenu(title: String, nodes: [AMRStableMenuNode]) -> UIMenu {
            UIMenu(title: title, children: nodes.map { buildElement($0) })
        }

        private func buildElement(_ node: AMRStableMenuNode) -> UIMenuElement {
            switch node {
            case let .item(id, title, subtitle, systemImage, isSelected, isDisabled, isDestructive):
                var attributes: UIMenuElement.Attributes = []
                if isDisabled { attributes.insert(.disabled) }
                if isDestructive { attributes.insert(.destructive) }
                let image = systemImage.flatMap { UIImage(systemName: $0) }
                let action = UIAction(
                    title: title,
                    subtitle: subtitle,
                    image: image,
                    attributes: attributes,
                    state: isSelected ? .on : .off
                ) { [weak self] _ in
                    HapticsManager.selection()
                    self?.onSelect(id)
                }
                return action

            case let .section(title, children):
                return UIMenu(
                    title: title,
                    options: .displayInline,
                    children: children.map { buildElement($0) }
                )

            case let .submenu(title, systemImage, children):
                return UIMenu(
                    title: title,
                    image: systemImage.flatMap { UIImage(systemName: $0) },
                    children: children.map { buildElement($0) }
                )
            }
        }
    }
}

@MainActor
private final class StableMenuUIButton: UIButton {
    private var lastSignature: [AMRStableMenuNode]?
    private var lastTitle: String?
    private var isMenuPresented = false
    private var pendingMenu: UIMenu?
    var onPresentationChanged: ((Bool) -> Void)?

    func needsMenuRebuild(signature: [AMRStableMenuNode], title: String) -> Bool {
        lastSignature != signature || lastTitle != title
    }

    func applyMenuIfNeeded(_ newMenu: UIMenu, signature: [AMRStableMenuNode], title: String) {
        guard needsMenuRebuild(signature: signature, title: title) else { return }
        lastSignature = signature
        lastTitle = title
        if isMenuPresented {
            pendingMenu = newMenu
        } else {
            menu = newMenu
        }
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        isMenuPresented = true
        onPresentationChanged?(true)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        isMenuPresented = false
        onPresentationChanged?(false)
        if let pending = pendingMenu {
            pendingMenu = nil
            menu = pending
        }
    }
}
