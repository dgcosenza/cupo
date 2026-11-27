import CoreGraphics

/// Which edges of the account list have rows scrolled out of sight beyond them. A list that fits shows neither edge.
struct MenuBarListEdges: Equatable {
    /// `true` when rows lie above the visible part of the list.
    var hasRowsAbove: Bool
    /// `true` when rows lie below the visible part of the list.
    var hasRowsBelow: Bool

    /// Neither edge: the list fits, or it is not scrolled yet.
    static let none = MenuBarListEdges(hasRowsAbove: false, hasRowsBelow: false)

    /// The edges of a list scrolled `offset` points from its top, showing `visibleHeight` points of `contentHeight`. A
    /// difference under half a point is rounding rather than a hidden row, so it counts as no row.
    static func make(offset: CGFloat, visibleHeight: CGFloat, contentHeight: CGFloat) -> MenuBarListEdges {
        let tolerance: CGFloat = 0.5
        return MenuBarListEdges(
            hasRowsAbove: offset > tolerance,
            hasRowsBelow: offset + visibleHeight < contentHeight - tolerance
        )
    }
}
