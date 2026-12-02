import SwiftUI

/// Wrapping horizontal layout that prevents filter chips from clipping on narrower widths.
struct GCFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 5
    var verticalSpacing: CGFloat = 5

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let layout = computeRows(maxWidth: maxWidth, subviews: subviews)
        return layout.totalSize
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let layout = computeRows(maxWidth: bounds.width, subviews: subviews)
        for placement in layout.placements {
            let point = CGPoint(
                x: bounds.minX + placement.origin.x,
                y: bounds.minY + placement.origin.y
            )
            subviews[placement.index].place(
                at: point,
                proposal: ProposedViewSize(placement.size)
            )
        }
    }

    private struct Placement {
        let index: Int
        let origin: CGPoint
        let size: CGSize
    }

    private struct LayoutResult {
        let placements: [Placement]
        let totalSize: CGSize
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> LayoutResult {
        var placements: [Placement] = []
        placements.reserveCapacity(subviews.count)

        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxUsedWidth: CGFloat = 0

        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)

            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + verticalSpacing
                rowHeight = 0
            }

            placements.append(Placement(
                index: index,
                origin: CGPoint(x: currentX, y: currentY),
                size: size
            ))

            currentX += size.width
            maxUsedWidth = max(maxUsedWidth, currentX)
            currentX += horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }

        let totalHeight = subviews.isEmpty ? 0 : currentY + rowHeight
        let resolvedWidth = maxWidth.isFinite ? maxWidth : maxUsedWidth
        return LayoutResult(
            placements: placements,
            totalSize: CGSize(width: resolvedWidth, height: totalHeight)
        )
    }
}
