import AMRKit
import SwiftUI

/// Stable identity wrapper for upcoming queue tracks so duplicate songs in the same queue
/// retain distinct SwiftUI identities across drag-and-drop moves.
struct AMRQueueRowEntry: Identifiable, Equatable {
    let id: String
    let index: Int
    let track: TrackInfo

    static func build(from tracks: [TrackInfo]) -> [AMRQueueRowEntry] {
        var seen: [String: Int] = [:]
        return tracks.enumerated().map { idx, track in
            let base = track.id.isEmpty ? "\(track.name)|\(track.artist)" : track.id
            let occ = seen[base] ?? 0
            seen[base] = occ + 1
            return AMRQueueRowEntry(id: "\(base)#\(occ)", index: idx, track: track)
        }
    }
}

/// 120Hz ProMotion Linn Kazoo / Apple Music-style live-displacement Drag & Drop container
/// for Upcoming Queue tracks (shared by `QueueContentView` and StandBy `TVModeView`).
///
/// Supports BOTH:
/// 1. Instant single-touch drag on the right-side `≡` grip handle (`AMRQueueDragGripHandle`)
/// 2. 280ms long-press drag anywhere on an upcoming track row
struct AMRReorderableUpcomingStack<RowContent: View>: View {
    let tracks: [TrackInfo]
    let spacing: CGFloat
    let coordinateSpaceName: String
    var scrollProxy: ScrollViewProxy? = nil
    @Binding var isReordering: Bool
    let onDragActiveChanged: (Bool) -> Void
    let onMove: (Int, Int) -> Void
    @ViewBuilder let rowContent: (Int, TrackInfo, Bool, AnyView) -> RowContent

    @State private var draggingIndex: Int?
    @State private var hoveredTargetIndex: Int?
    @State private var dragTranslationY: CGFloat = 0
    @State private var frozenTracksDuringDrag: [TrackInfo]?
    @State private var rowHeights: [Int: CGFloat] = [:]
    @GestureState private var isGripTouchActive: Bool = false
    @GestureState private var isRowPressTouchActive: Bool = false

    private var entries: [AMRQueueRowEntry] {
        AMRQueueRowEntry.build(from: frozenTracksDuringDrag ?? tracks)
    }

    private var averageRowHeight: CGFloat {
        guard !rowHeights.isEmpty else { return 60 }
        let sum = rowHeights.values.reduce(0, +)
        return max(44, sum / CGFloat(rowHeights.count))
    }

    private var draggedRowStride: CGFloat {
        let base = draggingIndex.flatMap { rowHeights[$0] } ?? averageRowHeight
        return base + spacing
    }

    var body: some View {
        let items = entries

        VStack(spacing: spacing) {
            ForEach(items) { entry in
                let idx = entry.index
                let isDragged = (draggingIndex == idx)
                let offsetY = verticalOffset(for: idx)

                let gripHandle = AnyView(
                    AMRQueueDragGripHandle(isActive: isDragged)
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpaceName))
                                .updating($isGripTouchActive) { _, active, _ in
                                    active = true
                                }
                                .onChanged { value in
                                    handleDragChanged(sourceIndex: idx, translationY: value.translation.height, totalCount: items.count, items: items)
                                }
                                .onEnded { _ in
                                    handleDragEnded()
                                }
                        )
                )

                rowContent(idx, entry.track, isDragged, gripHandle)
                    .id(entry.id)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { newHeight in
                        if newHeight > 20, abs((rowHeights[idx] ?? 0) - newHeight) > 0.5 {
                            rowHeights[idx] = newHeight
                        }
                    }
                    .scaleEffect(isDragged ? 1.02 : 1.0)
                    .shadow(
                        color: isDragged ? Color.black.opacity(0.65) : .clear,
                        radius: isDragged ? 18 : 0,
                        y: isDragged ? 8 : 0
                    )
                    .zIndex(isDragged ? 100 : Double(idx) * 0.001)
                    .offset(y: offsetY)
                    .animation(
                        isDragged ? nil : .spring(response: 0.22, dampingFraction: 0.86),
                        value: offsetY
                    )
                    .animation(.spring(response: 0.20, dampingFraction: 0.82), value: isDragged)
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.28)
                            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpaceName)))
                            .updating($isRowPressTouchActive) { phase, active, _ in
                                switch phase {
                                case .second(true, _):
                                    active = true
                                default:
                                    break
                                }
                            }
                            .onChanged { phase in
                                switch phase {
                                case .first(true):
                                    break
                                case .second(true, let drag):
                                    handleDragChanged(
                                        sourceIndex: idx,
                                        translationY: drag?.translation.height ?? 0,
                                        totalCount: items.count,
                                        items: items
                                    )
                                default:
                                    break
                                }
                            }
                            .onEnded { _ in
                                handleDragEnded()
                            }
                    )
            }
        }
        .coordinateSpace(name: coordinateSpaceName)
        .onChange(of: isGripTouchActive || isRowPressTouchActive) { _, anyActive in
            // System gesture cancellation safety net: `.onEnded` never fires when iOS cancels a drag!
            if !anyActive && draggingIndex != nil {
                resetDragState()
            }
        }
        .onDisappear {
            if draggingIndex != nil || isReordering {
                resetDragState()
            }
        }
    }

    private func verticalOffset(for index: Int) -> CGFloat {
        guard let source = draggingIndex else { return 0 }
        if index == source {
            return dragTranslationY
        }
        let target = hoveredTargetIndex ?? source
        let stride = draggedRowStride
        if source < target, (source + 1)...target ~= index {
            return -stride
        }
        if target < source, target...(source - 1) ~= index {
            return stride
        }
        return 0
    }

    private func handleDragChanged(sourceIndex: Int, translationY: CGFloat, totalCount: Int, items: [AMRQueueRowEntry]) {
        guard totalCount > 1 else { return }
        if draggingIndex == nil {
            frozenTracksDuringDrag = tracks
            draggingIndex = sourceIndex
            hoveredTargetIndex = sourceIndex
            isReordering = true
            onDragActiveChanged(true)
            HapticsManager.transportAction()
        }
        guard draggingIndex == sourceIndex else { return }

        dragTranslationY = translationY
        let stride = max(44, draggedRowStride)
        let deltaSlots = Int((translationY / stride).rounded())
        let computedTarget = max(0, min(totalCount - 1, sourceIndex + deltaSlots))
        if computedTarget != hoveredTargetIndex {
            hoveredTargetIndex = computedTarget
            HapticsManager.selection()
            if let scrollProxy, items.indices.contains(computedTarget) {
                withAnimation(.easeOut(duration: 0.16)) {
                    scrollProxy.scrollTo(items[computedTarget].id, anchor: nil)
                }
            }
        }
    }

    private func handleDragEnded() {
        guard let from = draggingIndex else { return }
        let to = hoveredTargetIndex ?? from
        var noAnim = Transaction()
        noAnim.disablesAnimations = true
        withTransaction(noAnim) {
            draggingIndex = nil
            hoveredTargetIndex = nil
            dragTranslationY = 0
            frozenTracksDuringDrag = nil
            if from != to {
                onMove(from, to)
            }
        }
        isReordering = false
        onDragActiveChanged(false)
    }

    private func resetDragState() {
        draggingIndex = nil
        hoveredTargetIndex = nil
        dragTranslationY = 0
        frozenTracksDuringDrag = nil
        isReordering = false
        onDragActiveChanged(false)
    }
}

/// Crisp Apple Music / Linn Kazoo `≡` drag handle with generous 44×44pt hit zone.
struct AMRQueueDragGripHandle: View {
    let isActive: Bool

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 14.5, weight: .semibold))
            .foregroundStyle(isActive ? OLEDTheme.cyanICE : OLEDTheme.tertiaryText)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .accessibilityLabel(AMRLocalization.string("queue.drag_reorder", en: "Reorder track", ru: "Перетащить трек"))
    }
}
