import SwiftUI

/// The Overview’s card grid: equal-width columns, the cards flowing left to right and top to bottom, every card of a
/// row as tall as the tallest card of that row (DESIGN section 4). A card that spans two rows — the Antigravity card,
/// which is twice as tall as the others — closes its block instead: the cards beside it fill its height, so no half-row
/// is left empty. The measured heights decide the placement, through `OverviewLayout.grid`.
struct OverviewGridLayout: Layout {
    /// The gutter between cards, across and down, as in the grid metrics.
    var gutter: CGFloat = OverviewLayout.gutter
    /// The number of rows each card takes, in card order: 2 for the Antigravity card, 1 for every other card.
    var spans: [Int] = []

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let available = proposal.width ?? 0
        guard available.isFinite, available > 0 else {
            // Without a width there is nothing to divide; one stack measures the cards until the width arrives.
            let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: OverviewLayout.minimumCardWidth, height: nil)).height }
            return CGSize(width: 0, height: OverviewLayout.grid(heights: heights, spans: spans, columns: 1).height)
        }
        let columns = max(1, OverviewLayout.columnCount(available: available))
        let columnWidth = columnWidth(available: available, columns: columns)
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }
        return CGSize(width: available, height: OverviewLayout.grid(heights: heights, spans: spans, columns: columns).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = max(1, OverviewLayout.columnCount(available: bounds.width))
        let columnWidth = columnWidth(available: bounds.width, columns: columns)
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }
        let grid = OverviewLayout.grid(heights: heights, spans: spans, columns: columns)
        for (index, subview) in subviews.enumerated() {
            let placement = grid.placements[index]
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(placement.column) * (columnWidth + gutter), y: bounds.minY + placement.y),
                proposal: ProposedViewSize(width: columnWidth, height: placement.height)
            )
        }
    }

    /// The width of one column: the available width shared among `columns`, never above the card maximum.
    private func columnWidth(available: CGFloat, columns: Int) -> CGFloat {
        guard available.isFinite, available > 0 else { return OverviewLayout.minimumCardWidth }
        let content = (available - CGFloat(columns - 1) * gutter) / CGFloat(columns)
        return min(OverviewLayout.maximumCardWidth, max(0, content))
    }
}
