import CoreGraphics
import CupoCore

/// The width of the Overview’s content column and the placement of its cards. The summary tiles and the card grid share
/// one column, so their edges line up at every window width: the column is as wide as the grid can make its cards, and
/// never wider than the window allows.
enum OverviewLayout {
    /// The card widths the grid is built with (DESIGN section 4): at least 300 and at most 440 points per card.
    static let minimumCardWidth: CGFloat = 300
    static let maximumCardWidth: CGFloat = 440
    static let gutter: CGFloat = 16

    /// The number of card columns for `available` points: as many as fit at the minimum width. The count is capped so
    /// that an absurd width cannot overflow the conversion to an integer.
    static func columnCount(available: CGFloat) -> Int {
        guard available.isFinite, available > 0 else { return 0 }
        let fitting = min((available + gutter) / (minimumCardWidth + gutter), 1_000)
        return max(1, Int(fitting))
    }

    /// The content width for `available` points. With one card column the column is at most one card wide, so a narrow
    /// window gets a centred single column rather than tiles that stretch past the cards.
    static func contentWidth(available: CGFloat) -> CGFloat {
        let columns = columnCount(available: available)
        guard columns > 0 else { return 0 }
        let gridWidth = CGFloat(columns) * maximumCardWidth + CGFloat(columns - 1) * gutter
        return min(available, gridWidth)
    }

    /// The number of rows a card takes: the Antigravity card is twice as tall as the others, because it carries two
    /// groups of windows (DESIGN section 4), so it spans two rows and the cards beside it fill its height. Every other
    /// card spans one row.
    static func rowSpan(for provider: ProviderKind) -> Int {
        provider == .antigravity ? 2 : 1
    }

    /// Where one card sits in the grid: its column, its top edge, and its height.
    struct Placement: Equatable {
        /// The card’s column, 0-based from the left.
        var column: Int
        /// The card’s top edge, counted down from the top of the grid, with the gutters above it counted.
        var y: CGFloat
        /// The card’s height: the height of the tallest card of its row, never below its own measured height.
        var height: CGFloat
    }

    /// Every card’s placement, in card order, and the height of the whole grid.
    struct Grid: Equatable {
        var placements: [Placement]
        var height: CGFloat
    }

    /// The grid for the measured `heights`, in card order. Cards flow left to right and top to bottom. Every card of a
    /// row is as tall as the tallest card of that row, so the rows line up and a row reads as one band. A card that
    /// spans two rows (`spans`, 1 or 2 per card) closes its block instead: the two rows of cards beside it are as tall
    /// together as the card is, whichever side is taller, so no half-row is left empty. The gutter between cards is not
    /// counted in `heights`; the returned offsets count the gutters between the rows.
    static func grid(heights: [CGFloat], spans: [Int], columns: Int) -> Grid {
        let spans = heights.indices.map { index in
            index < spans.count ? min(2, max(1, spans[index])) : 1
        }
        guard !heights.isEmpty else { return Grid(placements: [], height: 0) }
        guard columns > 1 else {
            // One column: every card is a row of its own, at its own height.
            var placements: [Placement] = []
            var y: CGFloat = 0
            for height in heights {
                placements.append(Placement(column: 0, y: y, height: height))
                y += height + gutter
            }
            return Grid(placements: placements, height: max(0, y - gutter))
        }
        // Flow the cards into the first free slot, top to bottom and left to right.
        var taken: [Int: Set<Int>] = [:]
        var cells: [(row: Int, column: Int)] = []
        for span in spans {
            var row = 0
            var column = 0
            while taken[row]?.contains(column) == true || (span == 2 && taken[row + 1]?.contains(column) == true) {
                column += 1
                if column == columns {
                    column = 0
                    row += 1
                }
            }
            for covered in row..<(row + span) {
                taken[covered, default: []].insert(column)
            }
            cells.append((row, column))
        }
        // The natural height of each row: the tallest card that sits in it, a spanning card aside.
        var rowHeights = [CGFloat](repeating: 0, count: (cells.map(\.row).max() ?? 0) + 2)
        for (index, cell) in cells.enumerated() where spans[index] == 1 {
            rowHeights[cell.row] = max(rowHeights[cell.row], heights[index])
        }
        // Close every spanning card’s block: the two rows beside it are as tall together as the card is, whichever side
        // is taller. The extra height is shared equally between the two rows, so neither row drops below its own cards.
        var cardHeights = heights
        for (index, cell) in cells.enumerated() where spans[index] == 2 {
            let beside = rowHeights[cell.row] + gutter + rowHeights[cell.row + 1]
            if rowHeights[cell.row] > 0 && rowHeights[cell.row + 1] > 0 {
                if beside >= heights[index] {
                    cardHeights[index] = beside
                } else {
                    let extra = heights[index] - beside
                    rowHeights[cell.row] += extra / 2
                    rowHeights[cell.row + 1] += extra - extra / 2
                }
            } else if beside < heights[index] {
                // Nothing beside the card on one side: the empty row takes the rest of the card, and the cards the
                // other row holds keep their own height.
                if rowHeights[cell.row + 1] == 0 {
                    rowHeights[cell.row + 1] = heights[index] - rowHeights[cell.row] - gutter
                } else {
                    rowHeights[cell.row] = heights[index] - rowHeights[cell.row + 1] - gutter
                }
            }
        }
        // The top edge of every row.
        var rowTops = [CGFloat](repeating: 0, count: rowHeights.count)
        var y: CGFloat = 0
        for row in rowHeights.indices {
            rowTops[row] = y
            y += rowHeights[row] + gutter
        }
        let placements = cells.enumerated().map { index, cell in
            Placement(
                column: cell.column,
                y: rowTops[cell.row],
                height: spans[index] == 2 ? cardHeights[index] : rowHeights[cell.row]
            )
        }
        return Grid(placements: placements, height: placements.map { $0.y + $0.height }.max() ?? 0)
    }
}
