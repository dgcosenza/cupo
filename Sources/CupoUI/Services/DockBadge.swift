import Foundation
import CupoCore

/// What the Dock icon’s badge says: the percentage of the most constrained window while the setting is on, and nothing
/// otherwise. Decided apart from the controller so that the rule can be tested.
enum DockBadge {
    /// The settings the badge is worked out with. The badge is always the most constrained window, so it keeps its meaning
    /// when the menu bar shows an icon only or one pinned agent.
    static func summarySettings(_ settings: AppSettings) -> AppSettings {
        var summarySettings = settings
        summarySettings.menuBarStyle = .mostConstrained
        return summarySettings
    }

    /// The badge text for `summary`, or `nil` when the badge is off or there is no window to show.
    static func label(for summary: MenuBarSummary, showsBadge: Bool) -> String? {
        guard showsBadge, let text = summary.text, !text.isEmpty else { return nil }
        return text
    }

    /// When the badge is read again for a window’s reset, or `nil` when no read waits. A badge that is off shows nothing that
    /// a reset could change, so it waits for no reset.
    static func resetReadTime(showsBadge: Bool, nextReset: Date?) -> Date? {
        showsBadge ? nextReset : nil
    }
}
