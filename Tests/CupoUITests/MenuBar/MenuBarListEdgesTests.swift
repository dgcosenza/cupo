import CoreGraphics
import Testing
@testable import CupoUI

@Suite("Menu bar list edges")
struct MenuBarListEdgesTests {
    @Test("A list that fits shows no edge, since nothing lies beyond it")
    func fittingListHasNoEdges() {
        let edges = MenuBarListEdges.make(offset: 0, visibleHeight: 300, contentHeight: 300)
        #expect(edges == .none)
    }

    @Test("At the top of a long list only the bottom edge has rows beyond it")
    func topOfLongList() {
        let edges = MenuBarListEdges.make(offset: 0, visibleHeight: 434, contentHeight: 900)
        #expect(edges == MenuBarListEdges(hasRowsAbove: false, hasRowsBelow: true))
    }

    @Test("In the middle of a long list both edges have rows beyond them")
    func middleOfLongList() {
        let edges = MenuBarListEdges.make(offset: 200, visibleHeight: 434, contentHeight: 900)
        #expect(edges == MenuBarListEdges(hasRowsAbove: true, hasRowsBelow: true))
    }

    @Test("At the bottom of a long list only the top edge has rows beyond it")
    func bottomOfLongList() {
        let edges = MenuBarListEdges.make(offset: 466, visibleHeight: 434, contentHeight: 900)
        #expect(edges == MenuBarListEdges(hasRowsAbove: true, hasRowsBelow: false))
    }

    @Test("A difference under half a point is rounding, not a row hidden beyond the edge")
    func roundingIsNotARow() {
        #expect(MenuBarListEdges.make(offset: 0.4, visibleHeight: 434, contentHeight: 434.4) == .none)
        let justScrolled = MenuBarListEdges.make(offset: 0.6, visibleHeight: 434, contentHeight: 434)
        #expect(justScrolled == MenuBarListEdges(hasRowsAbove: true, hasRowsBelow: false))
    }

    @Test("A list pulled past its top during an overscroll has no rows above it")
    func overscrollAboveTheTop() {
        let edges = MenuBarListEdges.make(offset: -20, visibleHeight: 434, contentHeight: 900)
        #expect(edges == MenuBarListEdges(hasRowsAbove: false, hasRowsBelow: true))
    }
}
