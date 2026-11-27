import Foundation
import Testing
@testable import CupoCore

@Suite struct TokenFormatterTests {
    @Test func formatsWithThreeSignificantDigits() {
        let cases: [(Int, String)] = [
            (-5, "0"), (0, "0"), (950, "950"), (999, "999"), (1000, "1k"), (1200, "1.2k"), (12_400, "12.4k"),
            (310_000, "310k"), (999_499, "999k"), (999_500, "1M"), (1_000_000, "1M"), (14_200_000, "14.2M"),
            (286_400_000, "286M"), (1_390_000_000, "1.39B"),
        ]
        for (count, expected) in cases {
            #expect(TokenFormatter.string(count) == expected, "\(count)")
        }
    }

    @Test func summaryNeedsACount() {
        var window = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.4)
        #expect(TokenSummary.line(for: window) == nil)
        window.tokensUsed = 14_200_000
        #expect(TokenSummary.line(for: window) == "14.2M tokens used on this Mac")
        window.estimatedTokensLeft = 2_500_000
        #expect(TokenSummary.line(for: window) == "≈ 2.5M tokens left · 14.2M used on this Mac")
    }

    @Test func everyBoundaryOfEachUnitFormatsAsSpecified() {
        let cases: [(Int, String)] = [
            // The thousands: the last count shown in units, the first count that carries the next unit.
            (1, "1"), (99, "99"), (100, "100"), (999, "999"), (1_000, "1k"), (1_001, "1k"), (1_006, "1.01k"),
            (1_050, "1.05k"), (9_999, "10k"), (10_000, "10k"), (99_999, "100k"), (100_000, "100k"),
            (999_499, "999k"), (999_500, "1M"),
            // The millions.
            (1_000_000, "1M"), (1_050_000, "1.05M"), (9_999_999, "10M"), (10_000_000, "10M"), (99_900_000, "99.9M"),
            (999_499_999, "999M"), (999_500_000, "1B"),
            // The billions.
            (1_000_000_000, "1B"), (1_390_000_000, "1.39B"), (9_999_999_999, "10B"),
        ]
        for (count, expected) in cases {
            #expect(TokenFormatter.string(count) == expected, "\(count)")
        }
    }

    @Test func negativeCountsReadAsZeroWhateverTheirSize() {
        #expect(TokenFormatter.string(-1) == "0")
        #expect(TokenFormatter.string(-1_000_000) == "0")
        #expect(TokenFormatter.string(Int.min) == "0")
    }

    @Test func theLargestCountFormatsWithoutTrapping() {
        #expect(!TokenFormatter.string(Int.max).isEmpty)
    }

    @Test func theDecimalSeparatorIsAlwaysAPeriod() {
        // A comma-decimal locale must not change the text, which is what the English interface shows.
        let text = TokenFormatter.string(1_500)
        #expect(text == "1.5k")
        #expect(!text.contains(","))
    }

    @Test func aSummaryWithAZeroCountIsNil() {
        var window = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.4, tokensUsed: 0)
        #expect(TokenSummary.line(for: window) == nil)
        window.estimatedTokensLeft = 900
        #expect(TokenSummary.line(for: window) == nil)
    }

    @Test func aDisabledWindowHasNoTokenLine() {
        let window = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.4,
                                 isDisabled: true, tokensUsed: 14_200_000, estimatedTokensLeft: 2_500_000)
        #expect(TokenSummary.line(for: window) == nil)
    }

    @Test func aSummaryWithOnlyEstimatedTokensIsNil() {
        let window = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.4, estimatedTokensLeft: 900)
        #expect(TokenSummary.line(for: window) == nil)
    }

    @Test func theEstimateAlwaysCarriesTheApproximateSign() {
        let window = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.3,
                                 tokensUsed: 1_000, estimatedTokensLeft: 2_333)
        let line = TokenSummary.line(for: window)
        #expect(line == "≈ 2.33k tokens left · 1k used on this Mac")
        #expect(line?.hasPrefix("≈ ") == true)
    }

    /// The text that `TokenFormatter.string` gave before it used integer arithmetic: `String(format:locale:)` on the scaled value, with
    /// the same trimming and carry. The locale formatter rounds the decimal digits of the value, so it is the reference that the new
    /// code must reproduce exactly, and it is kept here for that purpose.
    private static func formattedWithLocaleFormatter(_ count: Int) -> String {
        guard count > 0 else { return "0" }
        guard count >= 1000 else { return String(count) }
        let units: [(threshold: Double, letter: String)] = [(1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "k")]
        let value = Double(count)
        for (index, unit) in units.enumerated() where value >= unit.threshold {
            let scaled = value / unit.threshold
            let decimals = scaled >= 100 ? 0 : (scaled >= 10 ? 1 : 2)
            var text = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), scaled)
            if text.contains(".") {
                while text.hasSuffix("0") { text.removeLast() }
                if text.hasSuffix(".") { text.removeLast() }
            }
            if text == "1000", index > 0 {
                return "1" + units[index - 1].letter
            }
            return text + unit.letter
        }
        return String(count)
    }

    @Test func tenThousandCountsFormatExactlyAsTheLocaleFormatterDid() {
        // Every unit, the decimal ties (such as 12 350 and 999 500), and random counts up to the largest Int.
        var counts: [Int] = (1...5_000).map { $0 * 1_013 }
        counts += [1_005, 1_015, 1_250, 12_250, 12_350, 125_000, 12_500, 999_499, 999_500, 99_950, 9_995, 1_000_000_000_000, Int.max]
        var state: UInt64 = 0x2545_F491_4F6C_DD1D
        while counts.count < 10_000 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            counts.append(Int(state >> 1))
        }

        let mismatches = counts.filter { TokenFormatter.string($0) != Self.formattedWithLocaleFormatter($0) }
        #expect(counts.count == 10_000)
        #expect(mismatches.isEmpty, "first mismatches: \(mismatches.prefix(5))")
    }

    @Test func decimalTiesRoundToTheEvenDigitOfTheCountAsTheFormatterAlwaysDid() {
        // 1.015 is stored just below 1.015, and binary rounding would give 1.01. The formatter rounds the digits, so the tie goes to
        // the even digit: 1.02, 5.06, 12.4 and 12.2.
        let cases: [(Int, String)] = [
            (1_005, "1k"), (1_015, "1.02k"), (1_125, "1.12k"), (5_065, "5.06k"), (9_995, "10k"), (12_250, "12.2k"), (12_350, "12.4k"),
        ]
        for (count, expected) in cases {
            #expect(TokenFormatter.string(count) == expected, "\(count)")
        }
    }
}
