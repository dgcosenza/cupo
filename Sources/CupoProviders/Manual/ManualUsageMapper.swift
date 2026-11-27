import Foundation
import CupoCore

/// Turns the windows that the user of a hand-maintained agent enters into the reading shown at a given instant.
///
/// The custom agent and the Gemini app both report this way. The reset schedule and the usage rule belong to
/// `ManualWindow`, which the editor’s preview uses too, so this type only maps those values to windows.
enum ManualUsageMapper {
    /// The reading of a hand-maintained agent at `now`, with one window per entry in the order entered.
    /// Throws `unavailable` when no window has been added yet.
    static func reading(for account: AgentAccount, now: Date) throws -> ProviderReading {
        guard !account.manualWindows.isEmpty else {
            throw ProviderError.unavailable(String(localized: "Add at least one window to this agent."))
        }
        return ProviderReading(
            windows: account.manualWindows.map { window(for: $0, now: now) },
            source: .manual,
            dataAsOf: latestEntry(in: account.manualWindows)
        )
    }

    /// One window at `now`: its next reset, and its entered usage while that usage belongs to the current period.
    /// A window whose usage is not known to belong to the current period reports no percentage, and its note says why.
    /// A window whose schedule is a placeholder has no reset time at all, whatever its reading; its duration is still the
    /// length of the current period, which is 30 days for a window that follows the calendar month.
    static func window(for manual: ManualWindow, now: Date) -> QuotaWindow {
        // An anchor that is not a finite date has no schedule. Its reset is unknown and no entered usage can be placed in
        // a period, so the window is never current. `nextReset(after:)` would invent a reset for it, so the check comes first.
        let hasSchedule = manual.anchor.timeIntervalSinceReferenceDate.isFinite
        let reading = hasSchedule ? manual.reading(at: now) : unplacedReading(manual)
        return QuotaWindow(
            id: "manual:\(manual.id.uuidString)",
            kind: manual.kind,
            title: displayTitle(manual.title),
            usedFraction: hasSchedule ? manual.currentUsedPercent(at: now) / 100 : 0,
            resetsAt: hasSchedule ? manual.knownNextReset(after: now) : nil,
            duration: manual.periodLength(at: now),
            note: note(for: reading),
            reading: reading
        )
    }

    /// The note that says why a window has no current reading: nothing was entered yet, or the last entry belongs to an
    /// earlier period. `nil` for a current reading, which needs no explanation.
    static func note(for reading: ReadingState) -> String? {
        switch reading {
        case .current: return nil
        case .missing: return WindowNotes.notEntered
        case .outdated: return WindowNotes.notUpdatedSinceReset
        }
    }

    /// The entered title without its surrounding white space, or "Window" when nothing else was entered.
    static func displayTitle(_ entered: String) -> String {
        let trimmed = entered.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Window") : trimmed
    }

    /// The reading of a window whose schedule is unknown. Nothing entered is `missing`. An entry is `outdated`, because it
    /// cannot be shown to belong to the current period.
    private static func unplacedReading(_ manual: ManualWindow) -> ReadingState {
        manual.hasEnteredUsage ? .outdated : .missing
    }

    /// When the most recent usage was entered, or `nil` when no window has any usage entered yet.
    private static func latestEntry(in windows: [ManualWindow]) -> Date? {
        windows.filter(\.hasEnteredUsage).map(\.usedUpdatedAt).max()
    }
}
