import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The token budgets the user types, and the number formats of OpenCode's facts.
@Suite struct OpenCodeTokenBudgetTests {
    // MARK: The grammar

    @Test func everySpellingOfACountIsRead() {
        let cases: [(String, Int)] = [
            ("250k", 250_000),
            ("250K", 250_000),
            ("5M", 5_000_000),
            ("5m", 5_000_000),
            ("1.5m", 1_500_000),
            ("1000000", 1_000_000),
            ("1,000,000", 1_000_000),
            ("1_000_000", 1_000_000),
            ("1 000 000", 1_000_000),
            (" 2.5 B ", 2_500_000_000),
            ("7b", 7_000_000_000),
            ("0.5k", 500),
            (".5M", 500_000),
            ("1.2346k", 1_235),
        ]
        for (text, expected) in cases {
            #expect(OpenCodeTokenBudget.parse(text) == expected, "\(text)")
        }
    }

    @Test func textThatNamesNoCountIsNil() {
        let texts = ["", "   ", "lots", "-5", "+5", "5MB", "1e6", "5.", ".", "k", "12x", "1.2.3", "5 k M", "NaN", "inf"]
        for text in texts {
            #expect(OpenCodeTokenBudget.parse(text) == nil, "\(text)")
        }
    }

    @Test func aCommaIsAThousandsSeparatorNotADecimalPoint() {
        // The spec makes commas thousands separators, so "5,5k" is 55 thousand rather than 5.5 thousand.
        #expect(OpenCodeTokenBudget.parse("5,5k") == 55_000)
    }

    @Test func aCountBeyondTheLimitIsNil() {
        #expect(OpenCodeTokenBudget.parse("99999999999999B") == nil)
        #expect(OpenCodeTokenBudget.parse("9000000001M") == nil)
        #expect(OpenCodeTokenBudget.parse("9000000000M") == 9_000_000_000_000_000)
    }

    // MARK: The reading of a setting

    @Test func aMissingOrZeroSettingMeansNoBudget() {
        #expect(OpenCodeTokenBudget.reading(nil) == .noBudget)
        #expect(OpenCodeTokenBudget.reading("0") == .noBudget)
        #expect(OpenCodeTokenBudget.reading("0k") == .noBudget)
    }

    @Test func aPositiveSettingIsTheNumberOfTokens() {
        #expect(OpenCodeTokenBudget.reading("5M") == .tokens(5_000_000))
    }

    @Test func aSettingThatIsNotANumberIsUnreadable() {
        #expect(OpenCodeTokenBudget.reading("lots") == .unreadable)
    }
}

/// The formats of OpenCode's facts and notes: dollars and whole counts.
@Suite struct OpenCodeFormatTests {
    @Test func dollarsAlwaysHaveTwoDecimalsAndAPeriod() {
        #expect(OpenCodeFormat.dollars(0.42) == "$0.42")
        #expect(OpenCodeFormat.dollars(13.75) == "$13.75")
        #expect(OpenCodeFormat.dollars(20) == "$20.00")
        #expect(OpenCodeFormat.dollars(1234.5) == "$1234.50")
    }

    @Test func aNegativeOrNonFiniteAmountReadsAsNothing() {
        #expect(OpenCodeFormat.dollars(-3) == "$0.00")
        #expect(OpenCodeFormat.dollars(.nan) == "$0.00")
        #expect(OpenCodeFormat.dollars(.infinity) == "$0.00")
    }

    @Test func countsAreWholeAndUngrouped() {
        #expect(OpenCodeFormat.count(50) == "50")
        #expect(OpenCodeFormat.count(1000) == "1000")
        #expect(OpenCodeFormat.count(38.4) == "38")
        #expect(OpenCodeFormat.count(38.6) == "39")
    }

    @Test func aNegativeOrHugeCountIsClampedWithoutTrapping() {
        #expect(OpenCodeFormat.count(-4) == "0")
        #expect(OpenCodeFormat.count(1e20) == "1000000000000000")
    }

    @Test func aNotANumberCountIsZeroWithoutTrapping() {
        #expect(OpenCodeFormat.count(.nan) == "0")
    }
}
