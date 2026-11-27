import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The window builders, each tested with the figures that the spec names and with the cases where a figure is missing.
@Suite struct OpenCodeWindowTests {
    /// The reference clock, Sunday 2026-10-11 15:53:20 UTC.
    private let now = Date(timeIntervalSince1970: 1_791_734_000)

    // MARK: OpenRouter free requests

    @Test func theFreeRequestsWindowShowsTheShareAndResetsAtTheNextUTCMidnight() throws {
        let free = OpenRouterAllowance.FreeRequests(used: 12, limit: 50, remaining: 38)
        let window = try #require(OpenCodeWindows.freeRequests(free, now: now))
        #expect(window.id == "openrouter_free_daily")
        #expect(window.kind == .daily)
        #expect(window.title == "OpenRouter free requests")
        #expect(window.usedFraction == 0.24)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_791_763_200))
        #expect(window.duration == 86_400)
        #expect(window.note == "38 of 50 requests left today")
        #expect(window.isDisabled == false)
    }

    @Test func aFreeRequestsWindowNeedsAPositiveLimit() {
        #expect(OpenCodeWindows.freeRequests(.init(used: 0, limit: 0, remaining: 0), now: now) == nil)
        #expect(OpenCodeWindows.freeRequests(.init(used: 1, limit: -5, remaining: 0), now: now) == nil)
    }

    @Test func theUsedCountIsTakenFromTheRemainingCountWhenItIsMissing() throws {
        let window = try #require(OpenCodeWindows.freeRequests(.init(used: nil, limit: 50, remaining: 38), now: now))
        #expect(window.usedFraction == 0.24)
        #expect(window.note == "38 of 50 requests left today")
    }

    @Test func theRemainingCountIsTakenFromTheUsedCountWhenItIsMissing() throws {
        let window = try #require(OpenCodeWindows.freeRequests(.init(used: 12, limit: 50, remaining: nil), now: now))
        #expect(window.usedFraction == 0.24)
        #expect(window.note == "38 of 50 requests left today")
    }

    @Test func aFreeRequestsWindowNeedsEitherCount() {
        #expect(OpenCodeWindows.freeRequests(.init(used: nil, limit: 50, remaining: nil), now: now) == nil)
    }

    @Test func anOverUsedDayReadsAsEmptyWithNothingLeft() throws {
        let window = try #require(OpenCodeWindows.freeRequests(.init(used: 60, limit: 50, remaining: nil), now: now))
        #expect(window.usedFraction == 1)
        #expect(window.note == "0 of 50 requests left today")
    }

    @Test func aLargeLimitIsWrittenWithoutGrouping() throws {
        let window = try #require(OpenCodeWindows.freeRequests(.init(used: 0, limit: 1000, remaining: 1000), now: now))
        #expect(window.note == "1000 of 1000 requests left today")
    }

    // MARK: OpenRouter budget

    @Test func theBudgetWindowShowsTheSpendAndTheDollarsLeft() throws {
        let budget = OpenRouterAllowance.Budget(limitUSD: 20, spendUSD: 6.25, remainingUSD: 13.75, resetInterval: "weekly", resetsAt: Date(timeIntervalSince1970: 1_792_368_000))
        let window = try #require(OpenCodeWindows.openRouterBudget(budget))
        #expect(window.id == "openrouter_budget")
        #expect(window.title == "OpenRouter budget")
        #expect(window.kind == .weekly)
        #expect(window.usedFraction == 0.3125)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_792_368_000))
        #expect(window.duration == 604_800)
        #expect(window.note == "$13.75 of $20.00 left")
    }

    @Test func theBudgetIntervalsMapToTheStandardKindsAndLengths() {
        let cases: [(String?, WindowKind, TimeInterval?)] = [
            ("daily", .daily, 86_400),
            ("weekly", .weekly, 604_800),
            ("monthly", .monthly, 2_592_000),
            ("hourly", .custom, nil),
            ("Weekly", .custom, nil),
            ("", .custom, nil),
            (nil, .custom, nil),
        ]
        for (interval, kind, duration) in cases {
            let budget = OpenRouterAllowance.Budget(limitUSD: 20, spendUSD: 1, remainingUSD: nil, resetInterval: interval, resetsAt: nil)
            let window = OpenCodeWindows.openRouterBudget(budget)
            #expect(window?.kind == kind, "interval \(interval ?? "nil")")
            #expect(window?.duration == duration, "interval \(interval ?? "nil")")
        }
    }

    @Test func aBudgetWindowNeedsAPositiveLimit() {
        #expect(OpenCodeWindows.openRouterBudget(.init(limitUSD: 0, spendUSD: 0, remainingUSD: 0, resetInterval: nil, resetsAt: nil)) == nil)
    }

    @Test func theSpendIsTakenFromTheRemainingAmountWhenItIsMissing() throws {
        let budget = OpenRouterAllowance.Budget(limitUSD: 20, spendUSD: nil, remainingUSD: 13.75, resetInterval: nil, resetsAt: nil)
        let window = try #require(OpenCodeWindows.openRouterBudget(budget))
        #expect(window.usedFraction == 0.3125)
        #expect(window.note == "$13.75 of $20.00 left")
    }

    @Test func aBudgetWithNeitherAmountIsAbsent() {
        #expect(OpenCodeWindows.openRouterBudget(.init(limitUSD: 20, spendUSD: nil, remainingUSD: nil, resetInterval: nil, resetsAt: nil)) == nil)
    }

    @Test func anOverspentBudgetReadsAsEmptyWithZeroLeft() throws {
        let budget = OpenRouterAllowance.Budget(limitUSD: 20, spendUSD: 25, remainingUSD: nil, resetInterval: nil, resetsAt: nil)
        let window = try #require(OpenCodeWindows.openRouterBudget(budget))
        #expect(window.usedFraction == 1)
        #expect(window.note == "$0.00 of $20.00 left")
    }

    @Test func aBudgetResetTimeThatHasPassedIsKeptAsTheAnswerStatesIt() throws {
        // The window is projected by the interface at display time; the provider reports the time the answer gave.
        let past = Date(timeIntervalSince1970: 1_790_000_000)
        let budget = OpenRouterAllowance.Budget(limitUSD: 20, spendUSD: 5, remainingUSD: 15, resetInterval: "weekly", resetsAt: past)
        let window = try #require(OpenCodeWindows.openRouterBudget(budget))
        #expect(window.resetsAt == past)
        #expect(window.usedFraction == 0.25)
    }

    @Test func aBudgetWithoutAResetTimeKeepsItsNote() throws {
        let budget = OpenRouterAllowance.Budget(limitUSD: 20, spendUSD: 5, remainingUSD: 15, resetInterval: "daily", resetsAt: nil)
        let window = try #require(OpenCodeWindows.openRouterBudget(budget))
        #expect(window.resetsAt == nil)
        #expect(window.note == "$15.00 of $20.00 left")
    }

    @Test func aBudgetNoteIsWrittenWithTwoDecimalsAndAPeriod() throws {
        let budget = OpenRouterAllowance.Budget(limitUSD: 1234.5, spendUSD: 0.5, remainingUSD: 1234, resetInterval: nil, resetsAt: nil)
        let window = try #require(OpenCodeWindows.openRouterBudget(budget))
        #expect(window.note == "$1234.00 of $1234.50 left")
    }

    @Test func theWindowKindOfAnIntervalIsCaseSensitive() {
        #expect(OpenCodeWindows.windowKind(of: "daily") == .daily)
        #expect(OpenCodeWindows.windowKind(of: "Daily") == .custom)
        #expect(OpenCodeWindows.windowKind(of: nil) == .custom)
    }

    // MARK: Token budgets

    @Test func aTokenBudgetWindowShowsTheShareTheTokensUsedAndTheEstimateLeft() {
        let resets = Date(timeIntervalSince1970: 1_791_763_200)
        let window = OpenCodeWindows.tokenBudget(id: "budget_daily", kind: .daily, title: "Daily token budget", budget: 5_000_000, used: 4_300_000, resetsAt: resets)
        #expect(window.id == "budget_daily")
        #expect(window.kind == .daily)
        #expect(window.usedFraction == 0.86)
        #expect(window.resetsAt == resets)
        #expect(window.duration == 86_400)
        #expect(window.tokensUsed == 4_300_000)
        #expect(window.estimatedTokensLeft == 700_000)
        #expect(window.note == nil)
    }

    @Test func aTokenBudgetExceededLeavesNothingLeft() {
        let window = OpenCodeWindows.tokenBudget(id: "budget_weekly", kind: .weekly, title: "Weekly token budget", budget: 100, used: 286, resetsAt: now)
        #expect(window.usedFraction == 1)
        #expect(window.estimatedTokensLeft == 0)
        #expect(window.duration == 604_800)
    }

    @Test func aTokenBudgetWithNoUseLeavesTheWholeBudget() {
        let window = OpenCodeWindows.tokenBudget(id: "budget_daily", kind: .daily, title: "Daily token budget", budget: 5_000, used: 0, resetsAt: now)
        #expect(window.usedFraction == 0)
        #expect(window.tokensUsed == 0)
        #expect(window.estimatedTokensLeft == 5_000)
    }

    // MARK: Exact remainders (P10.3)

    @Test func aTokenBudgetsRemainderIsTheBudgetLessTheUseAndIsMarkedExact() {
        let exceeded = OpenCodeWindows.tokenBudget(id: "budget_weekly", kind: .weekly, title: "Weekly token budget", budget: 100, used: 286, resetsAt: now)
        #expect(exceeded.tokensLeftIsExact == true)
        let partial = OpenCodeWindows.tokenBudget(id: "budget_daily", kind: .daily, title: "Daily token budget", budget: 5_000_000, used: 4_300_000, resetsAt: now)
        #expect(partial.estimatedTokensLeft == 700_000)
        #expect(partial.tokensLeftIsExact == true)
    }

    @Test func theOpenRouterWindowsNeverClaimAnExactTokenRemainder() throws {
        let free = try #require(OpenCodeWindows.freeRequests(.init(used: 12, limit: 50, remaining: 38), now: now))
        #expect(free.tokensLeftIsExact == false)
        let budget = try #require(OpenCodeWindows.openRouterBudget(
            .init(limitUSD: 20, spendUSD: 6.25, remainingUSD: 13.75, resetInterval: "weekly", resetsAt: nil)
        ))
        #expect(budget.tokensLeftIsExact == false)
    }
}
