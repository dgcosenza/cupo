import Foundation
import CupoCore

/// Composes OpenCode's reading from the usage totals, the OpenRouter answer, the newest rate-limit failure and the
/// budget settings. Pure: nothing is read or sent.
enum OpenCodeReading {
    /// The reading. The windows come in this order, each only when it applies: the OpenRouter free requests and budget,
    /// which need OpenCode to have used an OpenRouter model this week, then the daily token budget and the weekly token
    /// budget. The facts are the usage, the models of the week, the OpenRouter answer, the OpenRouter credit, the newest
    /// rate-limit failure, and any budget text that cannot be read.
    static func make(
        totals: OpenCodeTotals,
        openRouter: OpenRouterAnswer?,
        rateLimit: OpenCodeRateLimit?,
        dailyBudget: OpenCodeTokenBudget.Reading,
        weeklyBudget: OpenCodeTokenBudget.Reading,
        periods: OpenCodePeriods
    ) -> ProviderReading {
        ProviderReading(
            windows: windows(
                totals: totals,
                openRouter: openRouter,
                dailyBudget: dailyBudget,
                weeklyBudget: weeklyBudget,
                periods: periods
            ),
            facts: facts(
                totals: totals,
                openRouter: openRouter,
                rateLimit: rateLimit,
                dailyBudget: dailyBudget,
                weeklyBudget: weeklyBudget,
                periods: periods
            ),
            source: .localCache
        )
    }

    private static func facts(
        totals: OpenCodeTotals,
        openRouter: OpenRouterAnswer?,
        rateLimit: OpenCodeRateLimit?,
        dailyBudget: OpenCodeTokenBudget.Reading,
        weeklyBudget: OpenCodeTokenBudget.Reading,
        periods: OpenCodePeriods
    ) -> [UsageFact] {
        OpenCodeFacts.usage(totals)
            + OpenCodeFacts.models(totals.models)
            + OpenCodeFacts.openRouter(openRouter)
            + OpenCodeFacts.credits(openRouter)
            + OpenCodeFacts.rateLimit(rateLimit, now: periods.now)
            + OpenCodeFacts.unreadableBudgets(daily: dailyBudget, weekly: weeklyBudget)
    }

    private static func windows(
        totals: OpenCodeTotals,
        openRouter: OpenRouterAnswer?,
        dailyBudget: OpenCodeTokenBudget.Reading,
        weeklyBudget: OpenCodeTokenBudget.Reading,
        periods: OpenCodePeriods
    ) -> [QuotaWindow] {
        var windows: [QuotaWindow] = []
        if totals.usedOpenRouterToday, case .allowance(let allowance, _)? = openRouter {
            if let free = allowance.freeRequests, let window = OpenCodeWindows.freeRequests(free, now: periods.now) {
                windows.append(window)
            }
            if let budget = allowance.budget, let window = OpenCodeWindows.openRouterBudget(budget) {
                windows.append(window)
            }
        }
        if case .tokens(let limit) = dailyBudget {
            windows.append(OpenCodeWindows.tokenBudget(
                id: OpenCodeWindows.dailyBudgetID,
                kind: .daily,
                title: OpenCodeMessages.dailyBudgetTitle,
                budget: limit,
                used: totals.today.tokens,
                resetsAt: periods.dayEnd
            ))
        }
        if case .tokens(let limit) = weeklyBudget {
            windows.append(OpenCodeWindows.tokenBudget(
                id: OpenCodeWindows.weeklyBudgetID,
                kind: .weekly,
                title: OpenCodeMessages.weeklyBudgetTitle,
                budget: limit,
                used: totals.week.tokens,
                resetsAt: periods.weekEnd
            ))
        }
        return windows
    }
}
