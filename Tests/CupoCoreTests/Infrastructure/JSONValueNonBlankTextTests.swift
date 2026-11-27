import Foundation
import Testing
@testable import CupoCore

/// The one shared accessor for text that providers read: trimmed, and absent when blank (F19).
@Suite struct JSONValueNonBlankTextTests {
    @Test func surroundingWhitespaceIsRemoved() {
        #expect(JSONValue.string("  Pro \n").nonBlankText == "Pro")
    }

    @Test func blankTextAndNonTextValuesGiveNothing() {
        #expect(JSONValue.string(" \t\n").nonBlankText == nil)
        #expect(JSONValue.string("").nonBlankText == nil)
        #expect(JSONValue.number(7).nonBlankText == nil)
        #expect(JSONValue.bool(true).nonBlankText == nil)
        #expect(JSONValue.null.nonBlankText == nil)
        #expect(JSONValue.null["missing"].nonBlankText == nil)
    }
}
