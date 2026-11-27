import Foundation
import SwiftUI

/// Red, green and blue components in `0...1`, as parsed from `#RRGGBB` text.
struct HexRGB: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    static let white = HexRGB(red: 1, green: 1, blue: 1)
    static let black = HexRGB(red: 0, green: 0, blue: 0)

    /// Parses six hexadecimal digits with an optional leading `#`, ignoring surrounding whitespace. `nil` for anything else.
    static func parse(_ text: String) -> HexRGB? {
        var digits = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if digits.first == "#" {
            digits = digits.dropFirst()
        }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else {
            return nil
        }
        return HexRGB(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// This colour moved toward `other` by `amount`: `0` keeps it, `1` gives `other`.
    func mixed(with other: HexRGB, amount: Double) -> HexRGB {
        let t = UnitFraction.clamped(amount)
        return HexRGB(
            red: red + (other.red - red) * t,
            green: green + (other.green - green) * t,
            blue: blue + (other.blue - blue) * t
        )
    }
}

public extension Color {
    /// A colour from `#RRGGBB` text; the `#` is optional. `nil` when the text is not six hexadecimal digits.
    init?(hex: String) {
        guard let rgb = HexRGB.parse(hex) else { return nil }
        self.init(rgb: rgb)
    }
}

extension Color {
    /// The sRGB colour with the components of `rgb`.
    init(rgb: HexRGB) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}
