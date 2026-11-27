import Foundation

/// Marks the reset schedules that the first versions of Cupo filled in by themselves (E4.7). Those versions created every
/// hand-maintained window with a reset one period after the account was created, so the first reading showed a reset time
/// that nobody had set. A window that has never had usage entered and whose anchor is that instant, to within five
/// seconds, is such a placeholder. The migration runs once per load and changes nothing that the user entered.
enum PlaceholderSchedules {
    /// How far an anchor may lie from the instant the first versions wrote and still count as filled in.
    static let matchTolerance: TimeInterval = 5

    /// The accounts with `scheduleIsPlaceholder` set on every window that the first versions filled in, and whether any
    /// window changed. Accounts that are not hand-maintained are returned unchanged.
    static func migrated(_ accounts: [AgentAccount]) -> (accounts: [AgentAccount], changed: Bool) {
        var changed = false
        let result = accounts.map { account -> AgentAccount in
            guard ProviderCatalog.descriptor(for: account.provider).isManuallyTracked else { return account }
            var updated = account
            updated.manualWindows = account.manualWindows.map { window in
                guard !window.scheduleIsPlaceholder, isFilledIn(window, createdAt: account.createdAt) else { return window }
                var placeholder = window
                placeholder.scheduleIsPlaceholder = true
                changed = true
                return placeholder
            }
            return updated
        }
        return (result, changed)
    }

    /// `true` when `window` has never had usage entered and its anchor is `createdAt` plus its period, to within the tolerance.
    private static func isFilledIn(_ window: ManualWindow, createdAt: Date) -> Bool {
        guard !window.hasEnteredUsage else { return false }
        let filledIn = createdAt.addingTimeInterval(window.periodSeconds)
        return abs(window.anchor.timeIntervalSince(filledIn)) <= matchTolerance
    }
}
