import Foundation
import CupoCore

/// The rules that decide whether a window counts, from its reading. A hand-maintained window whose usage has never been
/// entered has a missing reading, and one whose period has ended has an outdated reading. Neither has a percentage that
/// is true, so neither is ranked, summarized or drawn with a figure.
enum ManualWindowNote {
    /// The sentence the manual provider sets on a window whose usage has never been entered. It is Core's own localized
    /// text, so a translation of that text reaches the interface through Core.
    static var notEntered: String { WindowNotes.notEntered }

    /// `true` when the window is hand-maintained and its usage has never been entered: its reading is missing.
    static func isNotEntered(_ window: QuotaWindow) -> Bool {
        window.reading == .missing
    }

    /// The windows of a snapshot that have a current reading at `now`, projected to `now`. A window without one is left
    /// out: it has no usage to rank, and it would otherwise read as 100% left. Projecting comes first, because a window
    /// whose reset has passed becomes outdated, and an outdated window is left out as well.
    static func summaryWindows(_ snapshot: UsageSnapshot?, now: Date) -> [QuotaWindow] {
        (snapshot?.windows ?? []).map { $0.projected(at: now) }.filter(\.hasCurrentReading)
    }

    /// The snapshots with the windows that have no current reading taken out, for the summaries that rank the windows of
    /// every agent, such as the menu bar and the Dock badge. Everything else of each snapshot is kept as it is.
    static func currentOnly(_ snapshots: [UUID: UsageSnapshot]) -> [UUID: UsageSnapshot] {
        snapshots.mapValues { snapshot in
            var current = snapshot
            current.windows = snapshot.windows.filter(\.hasCurrentReading)
            return current
        }
    }
}
