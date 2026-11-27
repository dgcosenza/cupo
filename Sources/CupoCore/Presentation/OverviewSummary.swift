import Foundation

/// Counts and the next reset across the enabled agents, for the dashboard header.
public struct OverviewSummary: Sendable, Equatable {
    /// The soonest reset of a window in use, with the names that identify it.
    public struct UpcomingReset: Sendable, Equatable {
        public var accountName: String
        public var windowTitle: String
        public var date: Date
    }

    /// The number of enabled accounts.
    public var trackedCount: Int
    /// The enabled accounts that need attention: a status other than ok, or a most constrained window at warning or above.
    public var attentionCount: Int
    /// The accounts and windows behind `attentionCount`, with a plain-word reason for each one.
    public var attentionItems: [AttentionItem]

    /// One account (and, when it is a window problem, that window) that needs attention, in plain words.
    public struct AttentionItem: Sendable, Equatable, Identifiable {
        /// The agent this item is about, which keeps two agents with the same name apart in the sheet.
        public var accountID: UUID
        public var accountName: String
        public var windowTitle: String?
        /// Why the account or window needs attention, such as "Could not update", "Needs sign-in" or "90% used".
        public var reason: String
        public var id: String { "\(accountID)-\(windowTitle ?? "")-\(reason)" }

        public init(accountID: UUID, accountName: String, windowTitle: String?, reason: String) {
            self.accountID = accountID
            self.accountName = accountName
            self.windowTitle = windowTitle
            self.reason = reason
        }
    }

    /// The soonest reset of a window that has usage, across the enabled accounts; `nil` when there is none.
    public var nextReset: UpcomingReset?

    /// The overview at `now`, counting enabled accounts only and reading their windows as projected at `now`.
    public static func make(accounts: [AgentAccount], snapshots: [UUID: UsageSnapshot], now: Date) -> OverviewSummary {
        let enabled = accounts.filter(\.isEnabled)
        var attentionCount = 0
        var attentionItems: [AttentionItem] = []
        var nextReset: UpcomingReset?
        for account in enabled {
            let snapshot = snapshots[account.id]
            let windows = (snapshot?.windows ?? []).map { $0.projected(at: now) }
            let needsAttention = snapshot?.status.isOK == false || isWarningOrWorse(WindowRanking.mostConstrained(windows))
            if needsAttention {
                attentionCount += 1
                if let status = snapshot?.status, !status.isOK {
                    attentionItems.append(AttentionItem(
                        accountID: account.id,
                        accountName: account.name,
                        windowTitle: nil,
                        reason: reasonFor(status)
                    ))
                } else if let window = WindowRanking.mostConstrained(windows),
                          let severity = Severity(window: window), severity >= .warning {
                    attentionItems.append(AttentionItem(
                        accountID: account.id,
                        accountName: account.name,
                        windowTitle: window.title,
                        reason: "\(Int((window.usedFraction * 100).rounded()))% used"
                    ))
                }
            }
            if let candidate = upcomingReset(for: account, windows: windows, now: now),
               nextReset.map({ candidate.date < $0.date }) ?? true {
                nextReset = candidate
            }
        }
        return OverviewSummary(trackedCount: enabled.count, attentionCount: attentionCount,
                               attentionItems: attentionItems, nextReset: nextReset)
    }

    private static func reasonFor(_ status: SnapshotStatus) -> String {
        switch status {
        case .ok: return ""
        case .needsAuthentication: return "Needs sign-in"
        case .unavailable: return "Unavailable"
        case .failed(let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Could not update" : trimmed
        }
    }

    private static func isWarningOrWorse(_ window: QuotaWindow?) -> Bool {
        guard let window, let severity = Severity(window: window) else { return false }
        return severity >= .warning
    }

    private static func upcomingReset(for account: AgentAccount, windows: [QuotaWindow], now: Date) -> UpcomingReset? {
        guard let window = WindowRanking.nextReset(windows, now: now), let date = window.resetsAt else { return nil }
        return UpcomingReset(accountName: account.name, windowTitle: window.title, date: date)
    }
}
