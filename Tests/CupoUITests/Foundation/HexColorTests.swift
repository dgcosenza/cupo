import SwiftUI
import Testing
@testable import CupoUI

@Suite("Hex colour parsing")
struct HexColorTests {
    @Test("Six hexadecimal digits parse with or without the hash, in either case",
          arguments: ["#D97757", "D97757", "#d97757", "d97757"])
    func parsesValidText(_ text: String) throws {
        let rgb = try #require(HexRGB.parse(text))
        #expect(abs(rgb.red - 217.0 / 255.0) < 1e-9)
        #expect(abs(rgb.green - 119.0 / 255.0) < 1e-9)
        #expect(abs(rgb.blue - 87.0 / 255.0) < 1e-9)
    }

    @Test("Surrounding spaces are ignored")
    func ignoresSurroundingSpaces() {
        #expect(HexRGB.parse("  #0A84FF \n") == HexRGB.parse("#0A84FF"))
    }

    @Test("Black and white map to the ends of the scale")
    func extremes() throws {
        let black = try #require(HexRGB.parse("#000000"))
        let white = try #require(HexRGB.parse("FFFFFF"))
        #expect(black == HexRGB.black)
        #expect(white == HexRGB.white)
    }

    @Test("Anything other than six hexadecimal digits is rejected",
          arguments: ["", "#", "#12345", "#1234567", "#GGGGGG", "D9775", "##D97757", "rgb(1,2,3)", "#12 456", "+12345"])
    func rejectsInvalidText(_ text: String) {
        #expect(HexRGB.parse(text) == nil)
    }

    @Test("The public initialiser returns nil for invalid text and a colour for valid text")
    func colourInitialiser() {
        #expect(Color(hex: "#D97757") != nil)
        #expect(Color(hex: "D97757") != nil)
        #expect(Color(hex: "#GGGGGG") == nil)
        #expect(Color(hex: "") == nil)
    }

    @Test("Mixing moves a colour toward the other one and clamps the amount")
    func mixing() {
        let halfway = HexRGB.black.mixed(with: .white, amount: 0.5)
        #expect(abs(halfway.red - 0.5) < 1e-9)
        #expect(abs(halfway.green - 0.5) < 1e-9)
        #expect(abs(halfway.blue - 0.5) < 1e-9)
        #expect(HexRGB.black.mixed(with: .white, amount: 2) == HexRGB.white)
        #expect(HexRGB.black.mixed(with: .white, amount: -1) == HexRGB.black)
    }
}
