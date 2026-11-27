import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The facts of OpenCode's reading: the usage of each period, the models of the week, the OpenRouter plan or failure and
/// credit, the newest rate-limit failure, and unreadable budgets.
@Suite struct OpenCodeFactsTests {
    @Test func theUsageFactsKeepTheirOrderAndLabels() {
        let totals = OpenCodeTotals(
            fiveHours: OpenCodeSpan(tokens: 1_250_000, cost: 0.42),
            today: OpenCodeSpan(tokens: 4_300_000, cost: 1.37),
            week: OpenCodeSpan(tokens: 286_400_000, cost: 8.72),
            models: [],
            usedOpenRouterToday: false
        )
        #expect(OpenCodeFacts.usage(totals).map(\.label) == ["Last 5 hours", "Today", "This week"])
        #expect(OpenCodeFacts.usage(totals).map(\.value) == ["1.25M tokens · $0.42", "4.3M tokens · $1.37", "286M tokens · $8.72"])
    }

    @Test func aPeriodValueOmitsTheCostWhenItIsZero() {
        #expect(OpenCodeFacts.usageValue(OpenCodeSpan(tokens: 1_250_000, cost: 0)) == "1.25M tokens")
        #expect(OpenCodeFacts.usageValue(OpenCodeSpan(tokens: 950, cost: 0)) == "950 tokens")
        #expect(OpenCodeFacts.usageValue(OpenCodeSpan.zero) == "0 tokens")
    }

    @Test func aPeriodValueUsesTheTokenFormatter() {
        #expect(OpenCodeFacts.usageValue(OpenCodeSpan(tokens: 1_390_000_000, cost: 0)) == "1.39B tokens")
        #expect(OpenCodeFacts.usageValue(OpenCodeSpan(tokens: 999_500, cost: 0)) == "1M tokens")
    }

    // MARK: The models of the week

    @Test func noModelsGivesNoModelsFact() {
        #expect(OpenCodeFacts.models([]).isEmpty)
    }

    @Test func theModelsFactNamesEachModelWithItsProvider() {
        let models = [
            OpenCodeModelUse(providerID: "opencode", modelID: "nemotron-3-ultra-free", tokens: 200_000_000),
            OpenCodeModelUse(providerID: "openrouter", modelID: "nvidia/nemotron-3-super-120b-a12b:free", tokens: 86_400_000),
        ]
        #expect(OpenCodeFacts.models(models) == [
            UsageFact(label: "Models this week", value: "nemotron-3-ultra-free, openrouter/nvidia/nemotron-3-super-120b-a12b:free"),
        ])
    }

    @Test func aModelWithoutAProviderIsNamedByIdentifierAlone() {
        let models = [OpenCodeModelUse(providerID: nil, modelID: "some-model", tokens: 1)]
        #expect(OpenCodeFacts.models(models) == [UsageFact(label: "Models this week", value: "some-model")])
    }

    @Test func theModelsFactCountsTheNamesBeyondTheLimit() {
        let models = (1...5).map { OpenCodeModelUse(providerID: "opencode", modelID: "model-\($0)", tokens: 1_000 - $0) }
        #expect(OpenCodeFacts.models(models) == [UsageFact(label: "Models this week", value: "model-1, model-2, model-3 and 2 more")])
    }

    /// The allowance of a key answer whose `data` holds only the given member.
    private func allowance(_ member: String) throws -> OpenRouterAllowance {
        try #require(OpenRouterAllowance(body: Data("{\"data\":{\(member)}}".utf8)))
    }

    // MARK: The OpenRouter plan

    @Test func aFreeKeyGivesTheFreeTierFact() throws {
        let free = try allowance("\"is_free_tier\":true")
        #expect(OpenCodeFacts.openRouter(.allowance(free, credits: nil)) == [UsageFact(label: "OpenRouter plan", value: "Free tier")])
    }

    @Test func aPaidKeyGivesThePaidFact() throws {
        let paid = try allowance("\"is_free_tier\":false")
        #expect(OpenCodeFacts.openRouter(.allowance(paid, credits: nil)) == [UsageFact(label: "OpenRouter plan", value: "Paid")])
    }

    @Test func anAllowanceThatDoesNotSayWhetherItIsFreeGivesNoPlanFact() throws {
        let unknown = try allowance("\"limit\":1")
        #expect(OpenCodeFacts.openRouter(.allowance(unknown, credits: nil)).isEmpty)
    }

    @Test func aRejectedOrUnreachableKeyGivesItsFact() {
        #expect(OpenCodeFacts.openRouter(.rejected) == [UsageFact(label: "OpenRouter", value: "The saved key was rejected.")])
        #expect(OpenCodeFacts.openRouter(.unreachable) == [UsageFact(label: "OpenRouter", value: "Not reachable right now.")])
    }

    @Test func noKeyGivesNoOpenRouterFact() {
        #expect(OpenCodeFacts.openRouter(nil).isEmpty)
    }

    // MARK: The OpenRouter credit

    @Test func aCreditWithNothingLoadedShowsTheAmountLeftAlone() throws {
        let credits = try #require(OpenRouterCredits(body: Data(OpenCodeFixtures.creditsFree.utf8)))
        let answer = OpenRouterAnswer.allowance(try allowance("\"is_free_tier\":true"), credits: credits)
        #expect(OpenCodeFacts.credits(answer) == [UsageFact(label: "OpenRouter credit", value: "$0.00 left")])
    }

    @Test func aCreditWithCreditLoadedShowsItOfTheTotal() throws {
        let credits = try #require(OpenRouterCredits(body: Data(OpenCodeFixtures.creditsPaid.utf8)))
        let answer = OpenRouterAnswer.allowance(try allowance("\"is_free_tier\":false"), credits: credits)
        #expect(OpenCodeFacts.credits(answer) == [UsageFact(label: "OpenRouter credit", value: "$17.50 of $25.00 left")])
    }

    @Test func aUsageAboveTheCreditReadsAsNothingLeft() throws {
        let credits = try #require(OpenRouterCredits(body: Data(#"{"data":{"total_credits":1,"total_usage":2.5}}"#.utf8)))
        let answer = OpenRouterAnswer.allowance(try allowance("\"is_free_tier\":false"), credits: credits)
        #expect(OpenCodeFacts.credits(answer) == [UsageFact(label: "OpenRouter credit", value: "$0.00 of $1.00 left")])
    }

    @Test func noCreditGivesNoCreditFact() throws {
        #expect(OpenCodeFacts.credits(OpenRouterAnswer.allowance(try allowance("\"is_free_tier\":true"), credits: nil)).isEmpty)
        #expect(OpenCodeFacts.credits(.rejected).isEmpty)
        #expect(OpenCodeFacts.credits(.unreachable).isEmpty)
        #expect(OpenCodeFacts.credits(nil).isEmpty)
    }

    // MARK: The rate-limit failures

    @Test func aRecentRateLimitGivesItsFactWithTheTimeAgo() {
        let hit = OpenCodeRateLimit(date: TestEnvironment.referenceNow.addingTimeInterval(-3600), modelID: nil)
        #expect(OpenCodeFacts.rateLimit(hit, now: TestEnvironment.referenceNow) == [
            UsageFact(label: "Free-model limit", value: "Hit 1h 00m ago"),
        ])
    }

    @Test func aRateLimitWithAModelNamesIt() {
        let hit = OpenCodeRateLimit(date: TestEnvironment.referenceNow.addingTimeInterval(-90), modelID: "mimo-v2.6-flash-free")
        #expect(OpenCodeFacts.rateLimit(hit, now: TestEnvironment.referenceNow) == [
            UsageFact(label: "Free-model limit", value: "Hit 1m 30s ago · mimo-v2.6-flash-free"),
        ])
    }

    @Test func anOldRateLimitGivesNoFact() {
        let old = OpenCodeRateLimit(date: TestEnvironment.referenceNow.addingTimeInterval(-OpenCodeLog.factWindow - 1), modelID: nil)
        #expect(OpenCodeFacts.rateLimit(old, now: TestEnvironment.referenceNow).isEmpty)
        #expect(OpenCodeFacts.rateLimit(nil, now: TestEnvironment.referenceNow).isEmpty)
    }

    @Test func eachUnreadableBudgetGivesOneFactNamedAfterItsWindow() {
        let both = OpenCodeFacts.unreadableBudgets(daily: .unreadable, weekly: .unreadable)
        #expect(both == [
            UsageFact(label: "Daily token budget", value: "Could not be read as a number of tokens."),
            UsageFact(label: "Weekly token budget", value: "Could not be read as a number of tokens."),
        ])
        #expect(OpenCodeFacts.unreadableBudgets(daily: .tokens(5), weekly: .noBudget).isEmpty)
        #expect(OpenCodeFacts.unreadableBudgets(daily: .noBudget, weekly: .unreadable).map(\.label) == ["Weekly token budget"])
    }
}
