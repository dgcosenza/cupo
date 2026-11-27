import Foundation
import SwiftUI

/// The colour of the symbol on an agent’s icon tile, chosen for contrast with the tint. A light tint takes a black symbol,
/// because a white one would be lost on it.
enum IconGlyph {
    /// The contrast ratio WCAG asks of a graphic such as a symbol, against the colour behind it.
    static let minimumContrast = 3.0

    /// The symbol’s colour on a tile of `tint`.
    static func color(on tint: HexRGB) -> Color {
        usesWhite(on: tint) ? .white : .black
    }

    /// `true` when a white symbol reaches the minimum contrast on `tint`, so the symbol is white; otherwise it is black.
    static func usesWhite(on tint: HexRGB) -> Bool {
        contrastWithWhite(tint) >= minimumContrast
    }

    /// The contrast ratio of white against `tint`, from their WCAG relative luminances.
    static func contrastWithWhite(_ tint: HexRGB) -> Double {
        (1 + 0.05) / (relativeLuminance(tint) + 0.05)
    }

    /// The WCAG relative luminance of a colour: 0 for black, 1 for white.
    static func relativeLuminance(_ rgb: HexRGB) -> Double {
        0.2126 * linear(rgb.red) + 0.7152 * linear(rgb.green) + 0.0722 * linear(rgb.blue)
    }

    /// One channel of a colour with its gamma removed, as WCAG defines it.
    private static func linear(_ channel: Double) -> Double {
        let value = min(max(channel, 0), 1)
        return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
}
