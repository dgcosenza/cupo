import Foundation
import CupoCore

/// The windows of OpenCode's reading: the free requests and the spending limit of the OpenRouter key, and the token budgets
/// the user sets. Each builder is pure and returns `nil` when its figures do not allow a window.
enum OpenCodeWindows {
    /// Identifier of the window of OpenRouter's free-model requests.
    static let freeRequestsID = "openrouter_free_daily"
    /// Identifier of the window of the OpenRouter key's spending limit.
    static let openRouterBudgetID = "openrouter_budget"
    /// Identifier of the window of the daily token budget.
    static let dailyBudgetID = "budget_daily"
    /// Identifier of the window of the weekly token budget.
    static let weeklyBudgetID = "budget_weekly"

    /// The daily window of OpenRouter's free-model requests. It resets at the next midnight in UTC. Nil without a positive limit.
    static func freeRequests(_ free: OpenRouterAllowance.FreeRequests, now: Date) -> QuotaWindow? {
        guard free.limit > 0, let used = free.used ?? free.remaining.map({ free.limit - $0 }) else {
            return nil
        }
        let left = max(0, free.remaining ?? (free.limit - used))
        return QuotaWindow(
            id: freeRequestsID,
            kind: .daily,
            title: OpenCodeMessages.freeRequestsTitle,
            usedFraction: used / free.limit,
            resetsAt: OpenCodePeriods.nextUTCMidnight(after: now),
            duration: WindowKind.daily.nominalDuration,
            note: OpenCodeMessages.freeRequestsLeft(OpenCodeFormat.count(left), of: OpenCodeFormat.count(free.limit))
        )
    }

    /// The window of the key's spending limit. Its length is the standard length of its reset interval. Nil without a positive limit.
    static func openRouterBudget(_ budget: OpenRouterAllowance.Budget) -> QuotaWindow? {
        guard budget.limitUSD > 0, let spent = budget.spendUSD ?? budget.remainingUSD.map({ budget.limitUSD - $0 }) else {
            return nil
        }
        let left = max(0, budget.remainingUSD ?? (budget.limitUSD - spent))
        let kind = windowKind(of: budget.resetInterval)
        return QuotaWindow(
            id: openRouterBudgetID,
            kind: kind,
            title: OpenCodeMessages.openRouterBudgetTitle,
            usedFraction: spent / budget.limitUSD,
            resetsAt: budget.resetsAt,
            duration: kind.nominalDuration,
            note: OpenCodeMessages.dollarsLeft(OpenCodeFormat.dollars(left), of: OpenCodeFormat.dollars(budget.limitUSD))
        )
    }

    /// The standard kind of a reset interval named `daily`, `weekly` or `monthly`. Any other interval is a custom window.
    static func windowKind(of interval: String?) -> WindowKind {
        switch interval ?? "" {
        case "daily": return .daily
        case "weekly": return .weekly
        case "monthly": return .monthly
        default: return .custom
        }
    }

    /// A token budget's window: the share of the budget that the period's tokens use, and the tokens left. The tokens left are
    /// exact, the budget less the tokens used, so the window is marked as such and not shown as an estimate. `budget` must be positive.
    static func tokenBudget(id: String, kind: WindowKind, title: String, budget: Int, used: Int, resetsAt: Date) -> QuotaWindow {
        QuotaWindow(
            id: id,
            kind: kind,
            title: title,
            usedFraction: Double(used) / Double(budget),
            resetsAt: resetsAt,
            duration: kind.nominalDuration,
            tokensUsed: used,
            estimatedTokensLeft: max(0, budget - used),
            tokensLeftIsExact: true
        )
    }
}
