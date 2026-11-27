import Foundation

/// Formats token counts compactly: three significant digits and a unit letter.
public enum TokenFormatter {
    /// `0`, `950`, `1.2k`, `12.4k`, `310k`, `1M`, `14.2M`, `286M`, `1.39B`, `2.4T`. Negative counts read as `0`.
    /// The decimal separator is always a period, whatever the locale.
    public static func string(_ count: Int) -> String {
        guard count > 0 else { return "0" }
        guard count >= 1000 else { return String(count) }
        let units: [(threshold: Double, exponent: Int, letter: String)] = [
            (1e12, 12, "T"), (1e9, 9, "B"), (1e6, 6, "M"), (1e3, 3, "k"),
        ]
        let value = Double(count)
        for (index, unit) in units.enumerated() where value >= unit.threshold {
            let text = significant(count: count, scaled: value / unit.threshold, exponent: unit.exponent)
            // Rounding can carry into the next unit ("1000k"): express it there instead.
            if text == "1000", index > 0 {
                return "1" + units[index - 1].letter
            }
            return text + unit.letter
        }
        return String(count)
    }

    /// `count` divided by 10^`exponent`, with three significant digits and no trailing zeros. `scaled` is that quotient as a double,
    /// and its size decides the number of decimals: none at 100 and above, one from 10, two below 10.
    private static func significant(count: Int, scaled: Double, exponent: Int) -> String {
        let decimals = scaled >= 100 ? 0 : (scaled >= 10 ? 1 : 2)
        let digits = decimals == 0
            ? roundedWhole(scaled)
            : roundedDigits(count, droppingDigits: exponent - decimals)
        let unit = powersOfTen[decimals]
        var text = String(digits / unit)
        guard decimals > 0 else { return text }
        var fraction = String(digits % unit)
        fraction = String(repeating: "0", count: decimals - fraction.count) + fraction
        while fraction.hasSuffix("0") { fraction.removeLast() }
        if !fraction.isEmpty {
            text += "." + fraction
        }
        return text
    }

    /// The powers of ten that the decimals of `significant` need.
    private static let powersOfTen: [UInt64] = [1, 10, 100]

    /// `value`, at least 1 and below 2^52, rounded to the nearest whole number with ties to even. It is computed from the exact binary
    /// value, where a tie such as 999.5 is exact, so it gives the digits that the formatter has always written for a number with no
    /// decimals. The integer arithmetic keeps it free of any formatter object.
    private static func roundedWhole(_ value: Double) -> UInt64 {
        // value = significand × 2^(exponent − 52) with a 53-bit significand, so `shift` is positive below 2^52.
        let significand = value.significandBitPattern | (UInt64(1) << 52)
        let shift = 52 - value.exponent
        let whole = significand >> shift
        let remainder = significand & ((UInt64(1) << shift) - 1)
        let half = UInt64(1) << (shift - 1)
        if remainder > half || (remainder == half && whole % 2 == 1) {
            return whole + 1
        }
        return whole
    }

    /// `count` divided by 10^`droppedDigits`, rounded to the nearest whole number with ties to even, on the digits of the count. The
    /// formatter rounds the decimal digits of the quotient, not its binary value: 1 015 ÷ 1 000 is 1.02, although 1.015 is stored just
    /// below itself. For a count below 10^15 those digits are exact, so integer arithmetic gives the same result.
    private static func roundedDigits(_ count: Int, droppingDigits droppedDigits: Int) -> UInt64 {
        var divisor = 1
        for _ in 0..<droppedDigits {
            divisor *= 10
        }
        let quotient = count / divisor
        let remainder = count % divisor
        let roundUp = remainder * 2 > divisor || (remainder * 2 == divisor && quotient % 2 == 1)
        return UInt64(roundUp ? quotient + 1 : quotient)
    }
}

/// The one-line token summary shown under a window.
public enum TokenSummary {
    /// "≈ 2.5M tokens left · 14.2M used on this Mac" when both figures exist and the remainder is an estimate,
    /// "700k tokens left · 4.3M used on this Mac" when the remainder is exact (a budget the user set),
    /// "14.2M tokens used on this Mac" when only the count exists and is above zero, otherwise `nil`.
    /// A disabled window has no figures, because its limit does not apply and its usage means nothing now,
    /// and neither has a window without a current reading.
    public static func line(for window: QuotaWindow) -> String? {
        guard !window.isDisabled, window.hasCurrentReading, let used = window.tokensUsed, used > 0 else { return nil }
        let usedText = TokenFormatter.string(used)
        guard let left = window.estimatedTokensLeft else {
            return String(localized: "\(usedText) tokens used on this Mac")
        }
        let leftText = TokenFormatter.string(left)
        if window.tokensLeftIsExact {
            return String(localized: "\(leftText) tokens left · \(usedText) used on this Mac")
        }
        return String(localized: "≈ \(leftText) tokens left · \(usedText) used on this Mac")
    }
}
