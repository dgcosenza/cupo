import Testing
@testable import CupoProviders

/// The plan name of each `subscriptionType` and `rateLimitTier` combination in docs/PROVIDERS.md (P1).
@Suite struct ClaudeCodePlanNameTests {
    @Test func namedSubscriptionsMapToTheirPlanNames() {
        #expect(ClaudeCodePlanName.make(subscriptionType: "pro", rateLimitTier: nil) == "Pro")
        #expect(ClaudeCodePlanName.make(subscriptionType: "team", rateLimitTier: nil) == "Team")
        #expect(ClaudeCodePlanName.make(subscriptionType: "enterprise", rateLimitTier: nil) == "Enterprise")
        #expect(ClaudeCodePlanName.make(subscriptionType: "free", rateLimitTier: nil) == "Free")
    }

    @Test func maxWithoutAMultiplierInItsTierIsJustMax() {
        #expect(ClaudeCodePlanName.make(subscriptionType: "max", rateLimitTier: nil) == "Max")
        #expect(ClaudeCodePlanName.make(subscriptionType: "max", rateLimitTier: "default_claude_ai") == "Max")
    }

    @Test func maxTiersNameTheirMultiplierWithATimesSign() {
        #expect(ClaudeCodePlanName.make(subscriptionType: "max", rateLimitTier: "default_claude_max_5x") == "Max 5\u{00D7}")
        #expect(ClaudeCodePlanName.make(subscriptionType: "max", rateLimitTier: "default_claude_max_20x") == "Max 20\u{00D7}")
    }

    @Test func multipliersOnlyApplyToMax() {
        #expect(ClaudeCodePlanName.make(subscriptionType: "pro", rateLimitTier: "default_claude_max_5x") == "Pro")
    }

    @Test func subscriptionMatchingIgnoresCase() {
        #expect(ClaudeCodePlanName.make(subscriptionType: "Pro", rateLimitTier: nil) == "Pro")
        #expect(ClaudeCodePlanName.make(subscriptionType: "MAX", rateLimitTier: "default_claude_max_20x") == "Max 20\u{00D7}")
    }

    @Test func anUnknownSubscriptionIsCapitalized() {
        #expect(ClaudeCodePlanName.make(subscriptionType: "ultra", rateLimitTier: nil) == "Ultra")
    }

    @Test func anAbsentOrBlankSubscriptionGivesNoPlan() {
        #expect(ClaudeCodePlanName.make(subscriptionType: nil, rateLimitTier: "default_claude_max_5x") == nil)
        #expect(ClaudeCodePlanName.make(subscriptionType: "", rateLimitTier: nil) == nil)
        #expect(ClaudeCodePlanName.make(subscriptionType: "   ", rateLimitTier: nil) == nil)
    }
}
