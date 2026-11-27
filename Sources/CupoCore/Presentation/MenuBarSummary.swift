import Foundation

/// What the menu bar item shows: the gauge, the optional percentage, and the window the gauge describes.
public struct MenuBarSummary: Sendable, Equatable {
    /// The used fraction the gauge draws; `nil` draws an empty gauge.
    public var usedFraction: Double?
    /// The headline percentage in the user’s display mode, e.g. "78%"; `nil` for icon-only or when there is no data.
    public var text: String?
    /// The severity of the window the gauge describes.
    public var severity: Severity
    /// The name of the account the gauge describes.
    public var accountName: String?
    /// The title of the window the gauge describes.
    public var windowTitle: String?

    /// The menu bar content for `settings` at `now`. Only enabled accounts count, and their windows are read as projected
    /// at `now`. A pinned account that is missing or disabled falls back to the most constrained window of all enabled accounts.
    public static func make(accounts: [AgentAccount], snapshots: [UUID: UsageSnapshot],
                            settings: AppSettings, now: Date) -> MenuBarSummary {
        let enabled = accounts.filter(\.isEnabled)
        let chosen: Pick?
        if settings.menuBarStyle == .pinnedAccount,
           let pinned = enabled.first(where: { $0.id == settings.menuBarAccountID }) {
            chosen = mostConstrained(in: [pinned], snapshots: snapshots, now: now)
        } else {
            chosen = mostConstrained(in: enabled, snapshots: snapshots, now: now)
        }
        guard let chosen else {
            return MenuBarSummary(usedFraction: nil, text: nil, severity: .normal, accountName: nil, windowTitle: nil)
        }
        let window = chosen.window
        let headline = PercentFormatter.headline(for: window, mode: settings.displayMode)
        return MenuBarSummary(
            usedFraction: FractionMath.clampedUnit(window.usedFraction),
            text: settings.menuBarStyle == .iconOnly ? nil : headline.value,
            severity: Severity(window: window) ?? .normal,
            accountName: chosen.account.name,
            windowTitle: window.title
        )
    }

    /// An account and the window chosen from it.
    private struct Pick {
        let account: AgentAccount
        let window: QuotaWindow
    }

    /// The most constrained projected window across the given accounts. Ties in usage go to the window that resets
    /// sooner, as in `WindowRanking`; a full tie goes to the account given first.
    private static func mostConstrained(in accounts: [AgentAccount], snapshots: [UUID: UsageSnapshot],
                                        now: Date) -> Pick? {
        var best: Pick?
        for account in accounts {
            let windows = (snapshots[account.id]?.windows ?? []).map { $0.projected(at: now) }
            guard let window = WindowRanking.mostConstrained(windows) else { continue }
            if let current = best, !WindowRanking.isMoreConstrained(window, than: current.window) { continue }
            best = Pick(account: account, window: window)
        }
        return best
    }
}
