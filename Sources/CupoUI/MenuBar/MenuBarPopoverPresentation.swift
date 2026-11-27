import Foundation
import CupoCore

/// The decisions the menu bar popover makes about what to list and what to say, kept free of views so they can be tested.
enum MenuBarPopoverPresentation {
    /// What stands in for the account list when the list has nothing in it.
    enum EmptyState: Equatable {
        /// The saved agents are still being read, so the list cannot yet say whether there are any.
        case loading
        /// The user has not added an agent yet.
        case noAccounts
        /// Agents exist, but every one of them is paused.
        case allPaused
    }

    /// The accounts the popover lists: the enabled ones, in the order the user arranged them.
    static func listedAccounts(_ accounts: [AgentAccount]) -> [AgentAccount] {
        accounts.filter(\.isEnabled)
    }

    /// Why nothing is listed, or `nil` when at least one agent is listed. Until the saved agents have been read, the
    /// list is loading and never says that there are none.
    static func emptyState(for accounts: [AgentAccount], hasLoaded: Bool) -> EmptyState? {
        guard hasLoaded else {
            return .loading
        }
        if accounts.isEmpty {
            return .noAccounts
        }
        return listedAccounts(accounts).isEmpty ? .allPaused : nil
    }

    /// Refresh All has work to do only when an agent is enabled, since paused agents are never refreshed.
    static func canRefreshAll(_ accounts: [AgentAccount]) -> Bool {
        !listedAccounts(accounts).isEmpty
    }

    /// The footer line for the soonest reset at `now`: "Next reset: Codex · 5-hour window in 1h 12m". The countdown runs to
    /// the reset’s nearest minute, as its clock time does. Once that time has come there is no countdown left to read, so the
    /// line says the window is resetting rather than "in now".
    static func nextResetLine(_ reset: OverviewSummary.UpcomingReset, now: Date) -> String {
        let detail = OverviewText.nextResetDetail(accountName: reset.accountName, windowTitle: reset.windowTitle)
        let resetsAt = ResetInstant.rounded(reset.date)
        guard resetsAt > now else {
            return String(localized: "Resetting now: \(detail)")
        }
        let countdown = CountdownFormatter.string(from: now, to: resetsAt)
        return String(localized: "Next reset: \(detail) in \(countdown)")
    }

    /// The moment the footer line changes next: the rounded reset, so that its ticks land on the text’s own changes.
    static func countdownTarget(for reset: OverviewSummary.UpcomingReset) -> Date {
        ResetInstant.rounded(reset.date)
    }
}
