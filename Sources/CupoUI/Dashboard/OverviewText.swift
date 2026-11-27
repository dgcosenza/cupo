import Foundation
import CupoCore

/// The words the Overview shows, decided here so the rules can be tested without the view.
enum OverviewText {
    /// "1 agent", "6 agents" and "0 agents".
    static func agentCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 agent") : String(localized: "\(count) agents")
    }

    /// "Updated 2m ago", for the newest successful refresh of any agent; `nil` when no refresh has succeeded yet.
    static func updatedSubtitle(snapshots: [UsageSnapshot], now: Date) -> String? {
        guard let newest = snapshots.compactMap(\.lastSuccessAt).max() else { return nil }
        return String(localized: "Updated \(AgeFormatter.string(since: newest, now: now))")
    }

    /// "Codex · 5-hour window": the agent and the window of the next reset. The window title comes from Core, so it is
    /// looked up as a localization key, as the cards and the forecast footer do.
    static func nextResetDetail(accountName: String, windowTitle: String) -> String {
        let title = String(localized: String.LocalizationValue(windowTitle))
        return String(localized: "\(accountName) · \(title)")
    }
}
