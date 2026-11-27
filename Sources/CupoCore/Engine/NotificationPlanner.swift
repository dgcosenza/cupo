import Foundation

/// Plans the notifications a successful refresh produces and records which ones were delivered.
public enum NotificationPlanner {
    /// Two reset times this close (in seconds) belong to the same window period.
    private static let samePeriodTolerance: TimeInterval = 120
    /// A window must have been at least this used before its reset is worth a notification.
    private static let resetNotificationMinimumUsage = 0.5
    /// A pace warning needs at least this share used, so the start of a window never raises one.
    private static let paceMinimumUsage = 0.25
    /// A pace warning is about a run-out that is at least this far ahead, not about the next few minutes.
    private static let paceMinimumLead: TimeInterval = 10 * 60
    /// A run-out closer to the reset than this is not worth a warning, because the window is nearly over.
    private static let paceMinimumMargin: TimeInterval = 15 * 60
    /// Ledger entries older than this are pruned. No window period lasts longer.
    private static let ledgerRetention: TimeInterval = 45 * 24 * 3600
    /// A provider reports usage as `1 - remaining` in binary floating point, so a level that is exactly reached can
    /// compute a few billionths short of it. The same tolerance `HistoryRecorder` uses keeps such a level reached.
    private static let comparisonTolerance = 1e-9

    /// The new notification events for one refresh, in window order, without duplicates and without any
    /// event already in `ledger`. Pace warnings are not planned here; see the overload that takes the history.
    ///
    /// Nothing is planned unless notifications are enabled, `current` is a success and a previous snapshot
    /// with windows exists. That prevents a burst of notifications on the first launch. Disabled windows
    /// are ignored, and a window without an enabled counterpart in `previous` counts as having been below every
    /// threshold and as belonging to another period. Threshold and pace notifications need a current reading now and,
    /// when the window had an earlier counterpart, a current reading then too, so a window that was never read produces
    /// none. `now` is not needed by these rules, which compare snapshots rather than clocks; both overloads take it so
    /// that they share their arguments.
    public static func events(account: AgentAccount, previous: UsageSnapshot?, current: UsageSnapshot,
                              settings: AppSettings, ledger: NotificationLedger, now: Date) -> [UsageNotificationEvent] {
        planned(account: account, previous: previous, current: current, settings: settings, ledger: ledger,
                now: now, history: nil)
    }

    /// The events of `events(account:previous:current:settings:ledger:now:)`, plus the pace warnings of the windows
    /// that `history` shows to be on course to run out before they reset.
    ///
    /// A pace warning is planned at most once per window period, when `settings.notifyOnPace` is on and the
    /// window is at least a quarter used, below the highest warning threshold, and forecast to run out at least
    /// ten minutes from now and at least fifteen minutes before its reset (see `Forecast`).
    public static func events(account: AgentAccount, previous: UsageSnapshot?, current: UsageSnapshot,
                              settings: AppSettings, ledger: NotificationLedger, now: Date,
                              history: [HistoryPoint]) -> [UsageNotificationEvent] {
        planned(account: account, previous: previous, current: current, settings: settings, ledger: ledger,
                now: now, history: history)
    }

    /// The ledger with `events` marked as delivered at `now`, and entries older than 45 days removed.
    /// An event that is already recorded keeps its original delivery time.
    public static func recording(_ events: [UsageNotificationEvent], in ledger: NotificationLedger,
                                 now: Date) -> NotificationLedger {
        var updated = ledger
        for event in events where updated.delivered[event.id] == nil {
            updated.delivered[event.id] = now
        }
        let cutoff = now.addingTimeInterval(-ledgerRetention)
        updated.delivered = updated.delivered.filter { $0.value >= cutoff }
        return updated
    }

    /// The events shared by both overloads. `history` is `nil` when pace warnings are not planned.
    private static func planned(account: AgentAccount, previous: UsageSnapshot?, current: UsageSnapshot,
                                settings: AppSettings, ledger: NotificationLedger, now: Date,
                                history: [HistoryPoint]?) -> [UsageNotificationEvent] {
        guard settings.notificationsEnabled, current.status.isOK,
              let previous, !previous.windows.isEmpty else { return [] }

        var result: [UsageNotificationEvent] = []
        var seenIDs = Set<String>()
        for window in current.windows where !window.isDisabled {
            let before = previous.windows.first { $0.id == window.id && !$0.isDisabled }
            // Threshold and pace notifications need a current reading now, and one before unless the window has no earlier
            // counterpart. A reset notification needs a current reading before (see `resetEvent`), so a window that reset
            // since its last reading still announces the reset, although it is outdated now.
            let isComparable = WindowRanking.reportsUsage(window) && (before.map(WindowRanking.reportsUsage) ?? true)
            var candidates: [UsageNotificationEvent?] = []
            if isComparable {
                candidates.append(thresholdEvent(account: account, window: window, before: before,
                                                 thresholds: settings.normalizedThresholds))
            }
            candidates.append(resetEvent(account: account, window: window, before: before, settings: settings))
            if isComparable, let history {
                candidates.append(paceEvent(account: account, window: window, current: current, history: history,
                                            settings: settings, now: now))
            }
            for case let event? in candidates where ledger.delivered[event.id] == nil {
                if seenIDs.insert(event.id).inserted {
                    result.append(event)
                }
            }
        }
        return result
    }

    /// The highest threshold the window has reached, when it was below that threshold before or belongs
    /// to another period now.
    private static func thresholdEvent(account: AgentAccount, window: QuotaWindow, before: QuotaWindow?,
                                       thresholds: [Int]) -> UsageNotificationEvent? {
        // Only the highest reached threshold is announced, so a jump past two levels gives one notification.
        let reached = thresholds.filter { window.usedFraction + comparisonTolerance >= fraction(percent: $0) }
        guard let crossed = reached.max() else { return nil }
        let wasBelow = before.map { $0.usedFraction + comparisonTolerance < fraction(percent: crossed) } ?? true
        let startedNewPeriod = before.map { !samePeriod($0.resetsAt, window.resetsAt) } ?? true
        guard wasBelow || startedNewPeriod else { return nil }
        return UsageNotificationEvent(
            kind: .thresholdCrossed(percentUsed: crossed),
            accountID: account.id,
            accountName: account.name,
            windowID: window.id,
            windowTitle: window.title,
            windowGroup: window.group,
            usedFraction: window.usedFraction,
            resetsAt: window.resetsAt,
            id: "threshold|\(account.id.uuidString)|\(window.id)|\(crossed)|\(periodKey(window.resetsAt))"
        )
    }

    /// A reset notification when a window that was at least half used, and had a current reading, moved to another period
    /// with less usage. The window may now be outdated: a hand-maintained window that reset since its entry still notifies.
    /// A window that was never read produces none.
    private static func resetEvent(account: AgentAccount, window: QuotaWindow, before: QuotaWindow?,
                                   settings: AppSettings) -> UsageNotificationEvent? {
        guard settings.notifyOnReset, let before, WindowRanking.reportsUsage(before),
              before.usedFraction >= resetNotificationMinimumUsage,
              !samePeriod(before.resetsAt, window.resetsAt),
              window.usedFraction < before.usedFraction else { return nil }
        return UsageNotificationEvent(
            kind: .windowReset,
            accountID: account.id,
            accountName: account.name,
            windowID: window.id,
            windowTitle: window.title,
            windowGroup: window.group,
            usedFraction: window.usedFraction,
            resetsAt: window.resetsAt,
            id: "reset|\(account.id.uuidString)|\(window.id)|\(periodKey(before.resetsAt))"
        )
    }

    /// A pace warning when the window is on course to run out at a sensible time before its reset (see the overload).
    private static func paceEvent(account: AgentAccount, window: QuotaWindow, current: UsageSnapshot,
                                  history: [HistoryPoint], settings: AppSettings,
                                  now: Date) -> UsageNotificationEvent? {
        guard settings.notifyOnPace, let resetsAt = window.resetsAt,
              window.usedFraction + comparisonTolerance >= paceMinimumUsage else { return nil }
        if let highest = settings.normalizedThresholds.max() {
            guard window.usedFraction + comparisonTolerance < fraction(percent: highest) else { return nil }
        }
        let forecast = Forecast.make(window: window, history: history, now: now,
                                     readingDate: current.effectiveDataDate)
        guard forecast.outlook == .willRunOut, let runsOutAt = forecast.runsOutAt,
              runsOutAt >= now.addingTimeInterval(paceMinimumLead),
              runsOutAt <= resetsAt.addingTimeInterval(-paceMinimumMargin) else { return nil }
        return UsageNotificationEvent(
            kind: .paceWarning(runsOutAt: runsOutAt),
            accountID: account.id,
            accountName: account.name,
            windowID: window.id,
            windowTitle: window.title,
            windowGroup: window.group,
            usedFraction: window.usedFraction,
            resetsAt: window.resetsAt,
            id: "pace|\(account.id.uuidString)|\(window.id)|\(periodKey(resetsAt))"
        )
    }

    /// The fraction a whole percentage stands for. Thresholds are compared as fractions because `used * 100`
    /// can round 57% down to 56.999…, which would miss a window that is exactly at the threshold.
    private static func fraction(percent: Int) -> Double {
        Double(percent) / 100
    }

    /// `true` when both reset times are unknown, or both are known and within the tolerance.
    private static func samePeriod(_ lhs: Date?, _ rhs: Date?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case let (left?, right?): return abs(left.timeIntervalSince(right)) <= samePeriodTolerance
        default: return false
        }
    }

    /// Whole minutes since 1970 of a reset time, or `none` when the reset time is unknown.
    private static func periodKey(_ resetsAt: Date?) -> String {
        guard let resetsAt else { return "none" }
        let minutes = (resetsAt.timeIntervalSince1970 / 60).rounded(.down)
        guard minutes.isFinite else { return "none" }
        // Bounded so that the conversion to an integer cannot trap on an absurd date.
        let bounded = min(max(minutes, -9.0e15), 9.0e15)
        return String(Int64(bounded))
    }
}
