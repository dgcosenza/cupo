import Foundation
import CupoCore

/// One window of the Update Usage sheet: the share used and the next reset, as the sheet opens with them and as the user
/// leaves them.
struct UsageUpdateRow: Equatable, Identifiable {
    /// The identifier of the hand-maintained window.
    let id: UUID
    /// The window’s title as the user typed it; the sheet shows it verbatim.
    let title: String
    /// The share used, `0...100`, as the Overview counts it. `nil` while the window has never been entered and no figure has
    /// been chosen for it: the sheet then shows a dash, and Save leaves the window not entered.
    var usedPercent: Double?
    /// The next reset of the window’s schedule.
    var resetsAt: Date
    /// The times the picker may set the reset to: from one second after now to one period later.
    let resetRange: ClosedRange<Date>
    /// `true` while the reset is only a suggestion: nobody has said when the window resets. The sheet then labels the
    /// reset field "Resets — check this date", and saving a share or a new reset confirms it.
    var isScheduleSuggested = false
}

/// The rules of the Update Usage sheet: which agents offer it, the figures it opens with, and how a save writes them back.
/// The window edits are the editor’s own rules, so a figure entered here means the same as one entered in the editor.
enum UsageUpdateRules {
    /// Whether the agent is tracked by hand, so that entering its current usage applies to it.
    static func offers(to descriptor: ProviderDescriptor) -> Bool {
        descriptor.isManuallyTracked
    }

    /// Whether Update Usage applies to this agent given its current snapshot: true for hand-maintained
    /// agents and for auto-first agents currently operating in manual fallback (such as Muse Code before `muse login`).
    static func offers(to descriptor: ProviderDescriptor, snapshot: UsageSnapshot?) -> Bool {
        descriptor.isManuallyTracked || snapshot?.source == .manual
    }

    /// The manual windows presented by the Update Usage sheet. For an agent in manual fallback that has
    /// no saved manual windows yet (such as a newly added Muse Code account before sign-in), seeds standard
    /// 5-hour and weekly placeholder windows so the user can enter usage immediately.
    static func editableWindows(for account: AgentAccount, now: Date) -> [ManualWindow] {
        if !account.manualWindows.isEmpty {
            return account.manualWindows
        }
        guard account.provider == .museCode else { return [] }
        return [StandardWindow.fiveHour, .weekly].map { standard in
            ManualWindow(
                title: standard.title,
                kind: standard.kind,
                periodSeconds: standard.duration,
                anchor: now.addingTimeInterval(standard.duration),
                usedPercent: 0,
                usedUpdatedAt: ManualWindow.neverEntered,
                scheduleIsPlaceholder: true
            )
        }
    }

    /// One row per window of `account`, showing the share and the reset that the Overview counts at `now`. A window
    /// without a current reading, whether never entered or outdated, has no share to show until one is chosen, so its row
    /// shows a dash rather than a zero.
    static func rows(for account: AgentAccount, now: Date) -> [UsageUpdateRow] {
        rows(for: account.manualWindows, now: now)
    }

    /// One row per manual window in `windows`.
    static func rows(for windows: [ManualWindow], now: Date) -> [UsageUpdateRow] {
        windows.map { window in
            UsageUpdateRow(
                id: window.id,
                title: ManualWindowEdit.displayTitle(window.title),
                usedPercent: window.reading(at: now) == .current ? ManualWindowEdit.usedPercent(of: window, at: now) : nil,
                resetsAt: ManualWindowEdit.shownReset(of: window, now: now),
                resetRange: ManualWindowEdit.resetRange(of: window, now: now),
                isScheduleSuggested: window.scheduleIsPlaceholder
            )
        }
    }

    /// `account` with the rows written into its windows. A window whose share and reset are as the sheet showed them is
    /// left as it is, so only the windows the user changed get a new entry time. A row for a window the account no longer
    /// has is ignored.
    static func apply(_ rows: [UsageUpdateRow], to account: AgentAccount, now: Date, seededWindows: [ManualWindow] = []) -> AgentAccount {
        var updated = account
        let baseWindows = account.manualWindows.isEmpty ? seededWindows : account.manualWindows
        let mapped = baseWindows.map { window in
            guard let row = rows.first(where: { $0.id == window.id }) else { return window }
            return written(row, into: window, now: now)
        }
        if account.manualWindows.isEmpty {
            // Only persist seeded windows if the user entered a figure or confirmed a schedule.
            let changed = mapped != baseWindows
            updated.manualWindows = changed ? mapped : []
        } else {
            updated.manualWindows = mapped
        }
        return updated
    }

    /// `window` with the reset and the share of `row` applied. The reset is changed first, because a schedule change
    /// settles the entered usage at `now`; the share is then compared with what the sheet showed at `now`. A window that
    /// has never been entered takes the share chosen for it, zero included, so its first entry is always written.
    private static func written(_ row: UsageUpdateRow, into window: ManualWindow, now: Date) -> ManualWindow {
        var edited = window
        if row.resetsAt != ManualWindowEdit.shownReset(of: window, now: now) {
            ManualWindowEdit.setNextReset(row.resetsAt, on: &edited, now: now)
        }
        guard let percent = row.usedPercent else { return edited }
        // The editor's rule decides whether the figure changed, so both surfaces write the same entry.
        ManualWindowEdit.setUsed(percent, on: &edited, now: now)
        return edited
    }
}
