import Foundation
import Testing
@testable import CupoCore

/// The token figures of a window are its fresh count, the four counts behind it and the estimate extrapolated from the
/// fresh count (E4.5).
@Suite struct TokenFiguresTests {
    private func makeWindow(used: Double) -> QuotaWindow {
        QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: used, duration: 18_000)
    }

    @Test func aTallyDominatedByCacheReadsShowsOnlyItsFreshTokensAsUsage() {
        var window = makeWindow(used: 0.42)
        let tally = TokenTally(input: 50, output: 10, cacheRead: 3_000_000, cacheWrite: 5)

        TokenFigures.apply(tally, to: &window)

        #expect(window.tokensUsed == 65)
        #expect(window.tokenBreakdown == tally)
        // 65 × 0.58 ÷ 0.42 is 89.8, rounded to 90.
        #expect(window.estimatedTokensLeft == 90)
    }

    @Test func theEstimateExtrapolatesFromTheFreshCountAloneNotFromTheTotal() {
        var window = makeWindow(used: 0.5)
        TokenFigures.apply(TokenTally(input: 100, output: 0, cacheRead: 9_900, cacheWrite: 0), to: &window)

        #expect(window.tokensUsed == 100)
        #expect(window.estimatedTokensLeft == 100)
    }

    @Test func aTallyWithoutFreshTokensHasNoEstimate() {
        var window = makeWindow(used: 0.42)
        TokenFigures.apply(TokenTally(input: 0, output: 0, cacheRead: 5_000_000, cacheWrite: 0), to: &window)

        #expect(window.tokensUsed == 0)
        #expect(window.tokenBreakdown?.cacheRead == 5_000_000)
        #expect(window.estimatedTokensLeft == nil)
    }

    @Test func aNewCountReplacesTheFiguresOfTheEarlierOne() {
        var window = makeWindow(used: 0.42)
        TokenFigures.apply(TokenTally(input: 1_000, output: 0, cacheRead: 0, cacheWrite: 0), to: &window)
        TokenFigures.apply(TokenTally(input: 10, output: 0, cacheRead: 0, cacheWrite: 0), to: &window)

        #expect(window.tokensUsed == 10)
        #expect(window.tokenBreakdown == TokenTally(input: 10, output: 0, cacheRead: 0, cacheWrite: 0))
    }
}
