import Foundation
import Testing
@testable import CupoCore

@Suite struct TokenEstimateTests {
    @Test func noEstimateWithoutCountedTokens() {
        #expect(TokenEstimate.tokensLeft(tokensUsed: nil, usedFraction: 0.5) == nil)
        #expect(TokenEstimate.tokensLeft(tokensUsed: 0, usedFraction: 0.5) == nil)
        #expect(TokenEstimate.tokensLeft(tokensUsed: -10, usedFraction: 0.5) == nil)
    }

    @Test func theShareUsedMustLieBetweenFivePercentAndNinetyNinePointFivePercent() {
        #expect(TokenEstimate.tokensLeft(tokensUsed: 1_000, usedFraction: 0.049) == nil)
        #expect(TokenEstimate.tokensLeft(tokensUsed: 1_000, usedFraction: 0.05) == 19_000)
        #expect(TokenEstimate.tokensLeft(tokensUsed: 1_000, usedFraction: 0.9949) != nil)
        #expect(TokenEstimate.tokensLeft(tokensUsed: 1_000, usedFraction: 0.995) == nil)
        #expect(TokenEstimate.tokensLeft(tokensUsed: 1_000, usedFraction: 1) == nil)
    }

    @Test func theEstimateIsTheRemainingShareOfTheTokensPerShareUsed() {
        // 1 000 tokens at 30% used: 1 000 × 0.7 ÷ 0.3 = 2 333.33, which rounds to 2 333.
        #expect(TokenEstimate.tokensLeft(tokensUsed: 1_000, usedFraction: 0.3) == 2_333)
        // At 60% used: 1 000 × 0.4 ÷ 0.6 = 666.67, which rounds up to 667.
        #expect(TokenEstimate.tokensLeft(tokensUsed: 1_000, usedFraction: 0.6) == 667)
        // Half used: the estimate equals what has been used.
        #expect(TokenEstimate.tokensLeft(tokensUsed: 4_200, usedFraction: 0.5) == 4_200)
    }

    @Test func anEstimateThatCannotBeRepresentedIsNilAndNeverTraps() {
        #expect(TokenEstimate.tokensLeft(tokensUsed: Int.max, usedFraction: 0.05) == nil)
    }

    @Test func theSpecifiedLimitsAreTheOnesTheEstimateUses() {
        #expect(TokenEstimate.minimumUsedFraction == 0.05)
        #expect(TokenEstimate.maximumUsedFraction == 0.995)
    }
}
