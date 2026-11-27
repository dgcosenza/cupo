import Foundation
import Testing
@testable import CupoProviders

@Suite struct MoneyFormatTests {
    @Test func dollarsPositive() {
        #expect(MoneyFormat.dollars(5.0) == "$5.00")
    }

    @Test func dollarsZero() {
        #expect(MoneyFormat.dollars(0.0) == "$0.00")
    }

    @Test func dollarsNegative() {
        #expect(MoneyFormat.dollars(-5.0) == "-$5.00")
    }

    @Test func dollarsNonFinite() {
        #expect(MoneyFormat.dollars(Double.infinity) == "$0.00")
        #expect(MoneyFormat.dollars(Double.nan) == "$0.00")
    }

    @Test func dollarsLarge() {
        #expect(MoneyFormat.dollars(1234567890.12) == "$1234567890.12")
    }

    @Test func moneyEachCurrency() {
        #expect(MoneyFormat.money(3.1, currency: "USD") == "$3.10")
        #expect(MoneyFormat.money(-3.1, currency: "CNY") == "-¥3.10")
        #expect(MoneyFormat.money(3.1, currency: "EUR") == "€3.10")
        #expect(MoneyFormat.money(-3.1, currency: "GBP") == "-£3.10")
        #expect(MoneyFormat.money(3.1, currency: "JPY") == "¥3.10")
        #expect(MoneyFormat.money(3.1, currency: "XYZ") == "XYZ 3.10")
    }

    @Test func moneyNegativeAllSymbols() {
        #expect(MoneyFormat.money(-1.0, currency: "USD") == "-$1.00")
        #expect(MoneyFormat.money(-1.0, currency: "CNY") == "-¥1.00")
        #expect(MoneyFormat.money(-1.0, currency: "EUR") == "-€1.00")
        #expect(MoneyFormat.money(-1.0, currency: "GBP") == "-£1.00")
        #expect(MoneyFormat.money(-1.0, currency: "JPY") == "-¥1.00")
    }

    @Test func amountPlain() {
        #expect(MoneyFormat.amount(5.0) == "5.00")
        #expect(MoneyFormat.amount(0.0) == "0.00")
        #expect(MoneyFormat.amount(-5.0) == "-5.00")
        #expect(MoneyFormat.amount(Double.infinity) == "0.00")
        #expect(MoneyFormat.amount(999999999999.99) == "999999999999.99")
    }

    @Test func smallNegativeRoundsToZeroWithoutSign() {
        #expect(MoneyFormat.dollars(-0.004) == "$0.00")
        #expect(MoneyFormat.dollars(-0.0049) == "$0.00")
        #expect(MoneyFormat.dollars(0.004) == "$0.00")
        #expect(MoneyFormat.amount(-0.004) == "0.00")
        #expect(MoneyFormat.money(-0.004, currency: "USD") == "$0.00")
        #expect(MoneyFormat.money(-0.004, currency: "EUR") == "€0.00")
        #expect(MoneyFormat.money(-0.004, currency: "XYZ") == "XYZ 0.00")
    }

    @Test func negativeAtHalfCentRoundingBoundaryKeepsSign() {
        #expect(MoneyFormat.dollars(-0.006) == "-$0.01")
        #expect(MoneyFormat.amount(-0.006) == "-0.01")
    }
}
