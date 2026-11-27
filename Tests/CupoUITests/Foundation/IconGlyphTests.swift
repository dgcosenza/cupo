import Testing
@testable import CupoUI

@Suite("Icon symbol contrast")
struct IconGlyphTests {
    @Test("The light presets take a black symbol, because white would be lost on them")
    func lightPresetsTakeBlack() throws {
        for hex in ["#FFCC00", "#FF9500", "#34C759", "#30B0C7"] {
            let tint = try #require(HexRGB.parse(hex))
            #expect(IconGlyph.usesWhite(on: tint) == false, "\(hex) should take a black symbol")
        }
    }

    @Test("The saturated presets and the provider defaults keep the white symbol")
    func darkerTintsKeepWhite() throws {
        for hex in ["#FF3B30", "#007AFF", "#5856D6", "#AF52DE", "#FF2D55", "#D97757", "#10A37F"] {
            let tint = try #require(HexRGB.parse(hex))
            #expect(IconGlyph.usesWhite(on: tint), "\(hex) should keep a white symbol")
        }
    }

    @Test("The contrast of white follows the WCAG ratio: one against white itself, twenty-one against black")
    func contrastIsTheWCAGRatio() {
        #expect(abs(IconGlyph.contrastWithWhite(HexRGB.white) - 1) < 0.001)
        #expect(abs(IconGlyph.contrastWithWhite(HexRGB.black) - 21) < 0.001)
    }
}
