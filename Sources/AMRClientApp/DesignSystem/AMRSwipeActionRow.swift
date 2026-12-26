import AMRKit
import SwiftUI

/// Descriptor for a revealed swipe action button inside `AMRSwipeActionRow`.
public struct AMRSwipeRowAction {
    public let systemImage: String
    public let title: String
    public let tint: Color
    public let action: () -> Void

    public init(systemImage: String, title: String, tint: Color, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.title = title
        self.tint = tint
        self.action = action
    }
}

/// ScrollView-safe horizontal swipe container for track rows and reorderable queue rows.
/// Never intercepts vertical ScrollView drags or long-press reorder gestures: locks onto horizontal
/// gestures only when `|dx| > |dy| * 1.5` and `|dx| > 14 pt`.
/// - Swipe right: triggers `leadingPrimary` (e.g. Play Next) on full swipe or reveals `leadingPrimary` + `leadingSecondary` (e.g. Add to Queue).
/// - Swipe left: triggers `trailingDestructive` (e.g. Remove from Queue / Add to Library) on full swipe or reveals the action pill.
public struct AMRSwipeActionRow<Content: View>: View {
    public var leadingPrimary: AMRSwipeRowAction?
    public var leadingSecondary: AMRSwipeRowAction?
    public var trailingAction: AMRSwipeRowAction?
    public var isDisabled: Bool
    public var cornerRadius: CGFloat
    @ViewBuilder public var content: () -> Content

    @State private var offsetX: CGFloat = 0
    @State private var settledOffsetX: CGFloat = 0
    @State private var didLockHorizontal: Bool = false
    @State private var didFireThresholdHaptic: Bool = false

    private let actionButtonWidth: CGFloat = 68
    private let fullSwipeThreshold: CGFloat = 138

    public init(
        leadingPrimary: AMRSwipeRowAction? = nil,
        leadingSecondary: AMRSwipeRowAction? = nil,
        trailingAction: AMRSwipeRowAction? = nil,
        isDisabled: Bool = false,
        cornerRadius: CGFloat = 11,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.leadingPrimary = leadingPrimary
        self.leadingSecondary = leadingSecondary
        self.trailingAction = trailingAction
        self.isDisabled = isDisabled
        self.cornerRadius = cornerRadius
        self.content = content
    }

    private var maxLeadingReveal: CGFloat {
        var count = 0
        if leadingPrimary != nil { count += 1 }
        if leadingSecondary != nil { count += 1 }
        return CGFloat(count) * actionButtonWidth
    }

    private var maxTrailingReveal: CGFloat {
        trailingAction != nil ? actionButtonWidth : 0
    }

    public var body: some View {
        ZStack {
            // Revealed action backdrop
            HStack(spacing: 0) {
                if offsetX > 1, (leadingPrimary != nil || leadingSecondary != nil) {
                    HStack(spacing: 4) {
                        if let leadingPrimary {
                            swipeButton(leadingPrimary, expandedWidth: offsetX > fullSwipeThreshold ? max(actionButtonWidth, offsetX - 8) : actionButtonWidth)
                        }
                        if let leadingSecondary, offsetX <= fullSwipeThreshold {
                            swipeButton(leadingSecondary, expandedWidth: actionButtonWidth)
                        }
                    }
                    .padding(.leading, 4)
                    .transition(.opacity)
                }

                Spacer(minLength: 0)

                if offsetX < -1, let trailingAction {
                    swipeButton(
                        trailingAction,
                        expandedWidth: -offsetX > fullSwipeThreshold ? max(actionButtonWidth, -offsetX - 8) : actionButtonWidth
                    )
                    .padding(.trailing, 4)
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

            content()
                .offset(x: offsetX)
                .contentShape(Rectangle())
                .simultaneousGesture(isDisabled ? nil : horizontalSwipeGesture)
                .onTapGesture {
                    if abs(offsetX) > 2 {
                        closeDrawer()
                    }
                }
        }
        .clipped()
    }

    private func swipeButton(_ item: AMRSwipeRowAction, expandedWidth: CGFloat) -> some View {
        Button {
            HapticsManager.transportAction()
            closeDrawer()
            item.action()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 14, weight: .bold))
                Text(item.title)
                    .font(.system(size: 9.5, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(.white)
            .frame(width: expandedWidth)
            .frame(maxHeight: .infinity)
            .background(item.tint, in: RoundedRectangle(cornerRadius: max(8, cornerRadius - 2), style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var horizontalSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .local)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if !didLockHorizontal {
                    guard abs(dx) > abs(dy) * 1.55 else { return }
                    didLockHorizontal = true
                }
                var proposed = settledOffsetX + dx
                if proposed > 0 && maxLeadingReveal == 0 {
                    proposed = 0
                }
                if proposed < 0 && maxTrailingReveal == 0 {
                    proposed = 0
                }
                // Rubber-band clamp beyond threshold
                let maxPos = maxLeadingReveal > 0 ? fullSwipeThreshold + 32 : 0
                let minNeg = maxTrailingReveal > 0 ? -(fullSwipeThreshold + 32) : 0
                let clamped = min(maxPos, max(minNeg, proposed))
                offsetX = clamped

                let pastThreshold = (clamped > fullSwipeThreshold && leadingPrimary != nil)
                    || (-clamped > fullSwipeThreshold && trailingAction != nil)
                if pastThreshold && !didFireThresholdHaptic {
                    didFireThresholdHaptic = true
                    HapticsManager.selection()
                } else if !pastThreshold && didFireThresholdHaptic {
                    didFireThresholdHaptic = false
                }
            }
            .onEnded { value in
                defer {
                    didLockHorizontal = false
                    didFireThresholdHaptic = false
                }
                guard didLockHorizontal || abs(offsetX - settledOffsetX) > 2 else { return }
                let predicted = offsetX + value.velocity.width * 0.06
                if (offsetX > fullSwipeThreshold || predicted > fullSwipeThreshold + 40), let leadingPrimary {
                    HapticsManager.transportAction()
                    closeDrawer()
                    leadingPrimary.action()
                } else if (-offsetX > fullSwipeThreshold || -predicted > fullSwipeThreshold + 40), let trailingAction {
                    HapticsManager.transportAction()
                    closeDrawer()
                    trailingAction.action()
                } else if offsetX > maxLeadingReveal * 0.42 && maxLeadingReveal > 0 {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                        offsetX = maxLeadingReveal + 8
                        settledOffsetX = offsetX
                    }
                } else if -offsetX > maxTrailingReveal * 0.42 && maxTrailingReveal > 0 {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                        offsetX = -(maxTrailingReveal + 8)
                        settledOffsetX = offsetX
                    }
                } else {
                    closeDrawer()
                }
            }
    }

    private func closeDrawer() {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
            offsetX = 0
            settledOffsetX = 0
        }
    }
}
