import Foundation
import CupoCore

/// The account that "Add Agent" opens for a well-known tool: a hand-maintained account named after the tool, with the tool’s
/// symbol and tint, the windows the template gives, the plan note as its notes, and the template recorded in its settings.
/// The user checks it and then saves it, so nothing is added before the form is confirmed.
///
/// The interface builds the account itself, by the rule that `AccountFactory.makeAccount(template:existing:now:)` will hold in
/// CupoCore. When that function is published, this draft is replaced by a call to it.
enum AgentTemplateDraft {
    /// The draft of `template`, named uniquely among `existing` and placed after them.
    static func make(_ template: AgentTemplate, existing: [AgentAccount], now: Date) -> AgentAccount {
        AgentAccount(
            name: AccountFactory.uniqueName(base: template.displayName, existing: existing),
            provider: .manual,
            symbolName: template.fallbackSymbol,
            tintHex: template.tintHex,
            notes: template.planNote,
            settings: [ProviderSettingKey.templateID: template.id],
            manualWindows: template.windows.map { window(for: $0, now: now) },
            createdAt: now,
            sortIndex: nextSortIndex(existing)
        )
    }

    /// The hand-maintained window that a template window starts as. Its usage is not entered yet, so it reads "Not entered yet"
    /// until the user enters it. Its schedule is a placeholder too: the template only suggests when the window resets, so no
    /// reset time is shown until the user confirms one.
    static func window(for template: TemplateWindow, now: Date) -> ManualWindow {
        ManualWindow(
            title: template.title,
            kind: template.kind,
            periodSeconds: template.periodSeconds,
            anchor: anchor(for: template, now: now),
            usedPercent: 0,
            usedUpdatedAt: ManualWindow.neverEntered,
            followsCalendarMonth: template.followsCalendarMonth,
            scheduleIsPlaceholder: true
        )
    }

    /// The instant the window’s schedule is anchored on. A window that follows the calendar month starts on the first instant of
    /// the next month in UTC, so its first reset is that instant; any other window starts at `now`, and its first reset is one
    /// period later.
    static func anchor(for template: TemplateWindow, now: Date) -> Date {
        guard template.followsCalendarMonth else { return now }
        return ManualWindowEdit.utcCalendar.dateInterval(of: .month, for: now)?.end ?? now
    }

    /// The `sortIndex` that places a new account after every existing one.
    private static func nextSortIndex(_ existing: [AgentAccount]) -> Int {
        guard let highest = existing.map(\.sortIndex).max() else { return 0 }
        return highest < Int.max ? highest + 1 : Int.max
    }
}
