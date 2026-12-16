import SwiftUI

/// Pure geometry for the deck: packs half-width cards into rows of two, in
/// order, and gives full-width cards their own row. Shared by `DeckLayout`
/// and by drag hit-testing, so what you see and where you drop always agree.
enum DeckGeometry {
    struct Result: Equatable {
        var frames: [CGRect]
        /// Empty halves next to unpaired half cards (only when not stretching).
        var emptySlots: [CGRect]
        var height: CGFloat
    }

    /// - Parameters:
    ///   - stretchLoneHalves: an unpaired half card fills the row (normal mode)
    ///     or keeps half width and leaves an empty slot (library).
    ///   - height: the height of card `index` at the given width.
    static func layout(
        sizes: [CardSize],
        width: CGFloat,
        spacing: CGFloat,
        stretchLoneHalves: Bool,
        height: (_ index: Int, _ width: CGFloat) -> CGFloat
    ) -> Result {
        var frames = Array(repeating: CGRect.zero, count: sizes.count)
        var emptySlots: [CGRect] = []
        let halfWidth = (width - spacing) / 2
        var y: CGFloat = 0
        var index = 0

        while index < sizes.count {
            if index > 0 { y += spacing }
            if sizes[index] == .half, index + 1 < sizes.count, sizes[index + 1] == .half {
                let rowHeight = max(height(index, halfWidth), height(index + 1, halfWidth))
                frames[index] = CGRect(x: 0, y: y, width: halfWidth, height: rowHeight)
                frames[index + 1] = CGRect(x: halfWidth + spacing, y: y, width: halfWidth, height: rowHeight)
                y += rowHeight
                index += 2
            } else if sizes[index] == .half, !stretchLoneHalves {
                let rowHeight = height(index, halfWidth)
                frames[index] = CGRect(x: 0, y: y, width: halfWidth, height: rowHeight)
                emptySlots.append(CGRect(x: halfWidth + spacing, y: y, width: halfWidth, height: rowHeight))
                y += rowHeight
                index += 1
            } else {
                let rowHeight = height(index, width)
                frames[index] = CGRect(x: 0, y: y, width: width, height: rowHeight)
                y += rowHeight
                index += 1
            }
        }
        return Result(frames: frames, emptySlots: emptySlots, height: y)
    }

    /// The index at which a dragged card should be inserted among the other
    /// cards (`rest`) so that its slot is nearest the card's current center.
    /// Stays at `current` unless another slot is closer by `hysteresis` points,
    /// so the order doesn't flicker when the pointer sits between two slots.
    static func dropIndex(
        dragged: CardSize,
        rest: [CardSize],
        center: CGPoint,
        current: Int,
        width: CGFloat,
        spacing: CGFloat,
        draggedHeight: CGFloat,
        heights: [CGFloat],
        hysteresis: CGFloat = 12
    ) -> Int {
        func distance(at index: Int) -> CGFloat {
            var sizes = rest
            sizes.insert(dragged, at: index)
            let frame = layout(sizes: sizes, width: width, spacing: spacing, stretchLoneHalves: true) { i, _ in
                if i == index { return draggedHeight }
                return heights[i < index ? i : i - 1]
            }.frames[index]
            return hypot(frame.midX - center.x, frame.midY - center.y)
        }

        // A full card may only land between rows. Inserting it between two
        // halves that share a row would push each half onto a row of its own.
        let restFrames = layout(sizes: rest, width: width, spacing: spacing, stretchLoneHalves: true) { i, _ in
            heights[i]
        }.frames
        func isRowBoundary(_ index: Int) -> Bool {
            index == 0 || index == rest.count || restFrames[index].minY != restFrames[index - 1].minY
        }

        let current = min(max(current, 0), rest.count)
        let currentDistance = distance(at: current)
        var best = current
        var bestDistance = currentDistance
        for index in 0...rest.count where index != current && (dragged == .half || isRowBoundary(index)) {
            let d = distance(at: index)
            if d < bestDistance {
                best = index
                bestDistance = d
            }
        }
        return bestDistance < currentDistance - hysteresis ? best : current
    }
}

/// Lays out a flat list of cards using `DeckGeometry`. Because every card
/// stays a direct child (no per-row containers), reordering animates each
/// card to its new place, even when it moves to another row.
struct DeckLayout: Layout {
    let sizes: [CardSize]
    var spacing: CGFloat
    var stretchLoneHalves: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 316
        return CGSize(width: width, height: geometry(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = geometry(width: bounds.width, subviews: subviews).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    private func geometry(width: CGFloat, subviews: Subviews) -> DeckGeometry.Result {
        DeckGeometry.layout(
            sizes: subviews.indices.map { sizes.indices.contains($0) ? sizes[$0] : .full },
            width: width,
            spacing: spacing,
            stretchLoneHalves: stretchLoneHalves
        ) { index, width in
            subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
    }
}
