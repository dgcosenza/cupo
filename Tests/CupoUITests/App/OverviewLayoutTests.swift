import CoreGraphics
import Testing
import CupoCore
@testable import CupoUI

@Suite("Overview column width")
struct OverviewLayoutTests {
    @Test("Nothing available gives no column")
    func nothing() {
        #expect(OverviewLayout.contentWidth(available: 0) == 0)
        #expect(OverviewLayout.contentWidth(available: -40) == 0)
        #expect(OverviewLayout.contentWidth(available: .nan) == 0)
    }

    @Test("A window narrower than one card uses the whole width")
    func narrowest() {
        #expect(OverviewLayout.contentWidth(available: 200) == 200)
        #expect(OverviewLayout.contentWidth(available: 440) == 440)
    }

    @Test("A single card column is at most one card wide, so tiles and cards share an edge")
    func oneColumnIsCapped() {
        #expect(OverviewLayout.contentWidth(available: 528) == 440)
        #expect(OverviewLayout.contentWidth(available: 600) == 440)
    }

    @Test("Two columns use the width they need, capped at two maximum-width cards and a gutter")
    func twoColumns() {
        #expect(OverviewLayout.contentWidth(available: 616) == 616)
        #expect(OverviewLayout.contentWidth(available: 808) == 808)
        #expect(OverviewLayout.contentWidth(available: 900) == 896)
    }

    @Test("Three columns use the full width, because three cards fit within it")
    func threeColumns() {
        #expect(OverviewLayout.contentWidth(available: 1000) == 1000)
    }

    @Test("More columns follow the same rule, and an absurd width cannot overflow")
    func moreColumns() {
        #expect(OverviewLayout.contentWidth(available: 1400) == 1400)
        let huge = OverviewLayout.contentWidth(available: 1e300)
        #expect(huge.isFinite)
        #expect(huge <= 1e300)
        #expect(huge > 1400)
    }
}

@Suite("Overview grid placement")
struct OverviewGridPlacementTests {
    @Test("The column count follows the card widths, as the content width does")
    func columnCounts() {
        #expect(OverviewLayout.columnCount(available: 0) == 0)
        #expect(OverviewLayout.columnCount(available: -40) == 0)
        #expect(OverviewLayout.columnCount(available: .nan) == 0)
        #expect(OverviewLayout.columnCount(available: 200) == 1)
        #expect(OverviewLayout.columnCount(available: 528) == 1)
        #expect(OverviewLayout.columnCount(available: 600) == 1)
        #expect(OverviewLayout.columnCount(available: 616) == 2)
        #expect(OverviewLayout.columnCount(available: 808) == 2)
        #expect(OverviewLayout.columnCount(available: 900) == 2)
        #expect(OverviewLayout.columnCount(available: 1000) == 3)
        #expect(OverviewLayout.columnCount(available: 1400) == 4)
    }

    @Test("An absurd width cannot overflow the column count")
    func absurdWidth() {
        #expect(OverviewLayout.columnCount(available: 1e300) == 1_000)
    }

    @Test("Every card of a single column is a row of its own, at its measured height")
    func oneColumn() {
        let grid = OverviewLayout.grid(heights: [10, 20, 30], spans: [], columns: 1)
        #expect(grid.placements == [
            OverviewLayout.Placement(column: 0, y: 0, height: 10),
            OverviewLayout.Placement(column: 0, y: 26, height: 20),
            OverviewLayout.Placement(column: 0, y: 62, height: 30),
        ])
        #expect(grid.height == 92)
        #expect(OverviewLayout.grid(heights: [10], spans: [], columns: 0).placements
            == [OverviewLayout.Placement(column: 0, y: 0, height: 10)])
        #expect(OverviewLayout.grid(heights: [], spans: [], columns: 4) == OverviewLayout.Grid(placements: [], height: 0))
    }

    @Test("Every card of a row is as tall as the tallest card of that row")
    func rowsAreEven() {
        let grid = OverviewLayout.grid(heights: [100, 200, 50, 300, 150], spans: [], columns: 2)
        #expect(grid.placements == [
            OverviewLayout.Placement(column: 0, y: 0, height: 200),
            OverviewLayout.Placement(column: 1, y: 0, height: 200),
            OverviewLayout.Placement(column: 0, y: 216, height: 300),
            OverviewLayout.Placement(column: 1, y: 216, height: 300),
            OverviewLayout.Placement(column: 0, y: 532, height: 150),
        ])
        #expect(grid.height == 682)
    }

    @Test("A card that spans two rows takes the two rows beside it, and the cards beside it fill its height")
    func spanningCard() {
        // Seven cards in three columns, the second one double height: it takes the middle column of rows 0 and 1.
        let grid = OverviewLayout.grid(
            heights: [300, 700, 300, 300, 300, 300, 300],
            spans: [1, 2, 1, 1, 1, 1, 1],
            columns: 3
        )
        // The two rows beside the tall card share the extra height equally: 300 becomes 342.
        #expect(grid.placements == [
            OverviewLayout.Placement(column: 0, y: 0, height: 342),
            OverviewLayout.Placement(column: 1, y: 0, height: 700),
            OverviewLayout.Placement(column: 2, y: 0, height: 342),
            OverviewLayout.Placement(column: 0, y: 358, height: 342),
            OverviewLayout.Placement(column: 2, y: 358, height: 342),
            OverviewLayout.Placement(column: 0, y: 716, height: 300),
            OverviewLayout.Placement(column: 1, y: 716, height: 300),
        ])
        #expect(grid.height == 1016)
    }

    @Test("When the cards beside a spanning card are taller together, the spanning card grows instead")
    func spanningCardStretches() {
        let grid = OverviewLayout.grid(heights: [300, 500, 300, 400, 400], spans: [1, 2, 1, 1, 1], columns: 3)
        #expect(grid.placements == [
            OverviewLayout.Placement(column: 0, y: 0, height: 300),
            OverviewLayout.Placement(column: 1, y: 0, height: 716),
            OverviewLayout.Placement(column: 2, y: 0, height: 300),
            OverviewLayout.Placement(column: 0, y: 316, height: 400),
            OverviewLayout.Placement(column: 2, y: 316, height: 400),
        ])
        #expect(grid.height == 716)
    }

    @Test("A spanning card with no cards under it keeps its height, and the cards beside it stay untouched")
    func spanningCardLast() {
        let grid = OverviewLayout.grid(heights: [200, 200, 200, 600], spans: [1, 1, 1, 2], columns: 3)
        #expect(grid.placements == [
            OverviewLayout.Placement(column: 0, y: 0, height: 200),
            OverviewLayout.Placement(column: 1, y: 0, height: 200),
            OverviewLayout.Placement(column: 2, y: 0, height: 200),
            OverviewLayout.Placement(column: 0, y: 216, height: 600),
        ])
        #expect(grid.height == 816)
    }

    @Test("A span list shorter than the cards leaves the rest of the cards spanning one row")
    func spansRunOut() {
        let grid = OverviewLayout.grid(heights: [100, 100], spans: [], columns: 2)
        #expect(grid.placements.map(\.column) == [0, 1])
        #expect(grid.placements.allSatisfy { $0.height == 100 })
    }
}

@Suite("Overview row spans")
struct OverviewRowSpanTests {
    @Test("The Antigravity card spans two rows; every other card spans one")
    func spans() {
        #expect(OverviewLayout.rowSpan(for: .antigravity) == 2)
        #expect(OverviewLayout.rowSpan(for: .claudeCode) == 1)
        #expect(OverviewLayout.rowSpan(for: .grokBuild) == 1)
        #expect(OverviewLayout.rowSpan(for: .openCode) == 1)
        #expect(OverviewLayout.rowSpan(for: .manual) == 1)
    }
}
