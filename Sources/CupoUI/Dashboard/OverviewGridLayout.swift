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

    /// Cached grid measurement shared between `sizeThatFits` and `placeSubviews` within one layout pass,
    /// avoiding measuring every card twice on each countdown tick.
    struct Cache {
        var width: CGFloat = -1
        var columnWidth: CGFloat = 0
        var subviewCount: Int = 0
        var grid: OverviewLayout.Grid?
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.grid = nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let available = proposal.width ?? 0
        guard available.isFinite, available > 0 else {
            // Without a width there is nothing to divide; one stack measures the cards until the width arrives.
            let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: OverviewLayout.minimumCardWidth, height: nil)).height }
            cache.grid = nil
            return CGSize(width: 0, height: OverviewLayout.grid(heights: heights, spans: spans, columns: 1).height)
        }
        let columns = max(1, OverviewLayout.columnCount(available: available))
        let colWidth = columnWidth(available: available, columns: columns)
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: colWidth, height: nil)).height }
        let grid = OverviewLayout.grid(heights: heights, spans: spans, columns: columns)
        cache = Cache(width: available, columnWidth: colWidth, subviewCount: subviews.count, grid: grid)
        return CGSize(width: available, height: grid.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let colWidth: CGFloat
        let grid: OverviewLayout.Grid
        if let cachedGrid = cache.grid,
           cache.subviewCount == subviews.count,
           abs(cache.width - bounds.width) < 0.5 {
            colWidth = cache.columnWidth
            grid = cachedGrid
        } else {
            let columns = max(1, OverviewLayout.columnCount(available: bounds.width))
            colWidth = columnWidth(available: bounds.width, columns: columns)
            let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: colWidth, height: nil)).height }
            grid = OverviewLayout.grid(heights: heights, spans: spans, columns: columns)
            cache = Cache(width: bounds.width, columnWidth: colWidth, subviewCount: subviews.count, grid: grid)
        }
        for (index, subview) in subviews.enumerated() {
            let placement = grid.placements[index]
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(placement.column) * (colWidth + gutter), y: bounds.minY + placement.y),
                proposal: ProposedViewSize(width: colWidth, height: placement.height)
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
