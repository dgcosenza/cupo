import Foundation
import CupoCore

/// The sentence that asks for the usage of a hand-maintained agent whose windows are not all current. A missing window and
/// an outdated one get the same prominence: the footer offers Update Usage for both.
enum UpdatePrompt: Equatable {
    /// No usage has been entered for some window yet, so the agent needs its first figures.
    case start
    /// A window has reset since its usage was entered, so its figures must be entered again to keep tracking.
    case resume

    /// The prompt for `windows`, or `nil` when every window has a current reading or there is none.
    static func make(windows: [QuotaWindow]) -> UpdatePrompt? {
        let unread = windows.filter { !$0.hasCurrentReading }
        guard !unread.isEmpty else { return nil }
        return unread.contains { $0.reading == .outdated } ? .resume : .start
    }

    /// The sentence the footer shows.
    var text: String {
        switch self {
        case .start: return String(localized: "Enter your current usage to start tracking.")
        case .resume: return String(localized: "A window has reset. Enter your current usage to keep tracking.")
        }
    }
}

/// How an agent card lays out its windows, decided from the windows alone so that the rule can be tested.
enum AgentCardLayout: Equatable {
    /// No window to show.
    case empty
    /// One ungrouped window, drawn as one large gauge.
    case single
    /// Two ungrouped windows, drawn as two gauges side by side.
    case pair
    /// Three or more ungrouped windows: a compact list of bars.
    case list
    /// Windows under group names, such as Antigravity's model groups: the same gauges as the other agents, under their
    /// headings.
    case gaugeGroups

    static func make(windows: [QuotaWindow]) -> AgentCardLayout {
        if windows.isEmpty { return .empty }
        if windows.contains(where: { hasLabel($0.group) }) { return .gaugeGroups }
        switch windows.count {
        case 1: return .single
        case 2: return .pair
        default: return .list
        }
    }

    /// Whether the windows are a reading kept from an earlier success beneath a failed refresh, which the card dims.
    static func windowsAreStale(status: SnapshotStatus?, windows: [QuotaWindow]) -> Bool {
        guard let status else { return false }
        return !status.isOK && !windows.isEmpty
    }

    /// Whether the card shows its loading indicator: only an enabled agent that has no reading yet. A paused agent is
    /// never read, so its card must not wait for one.
    static func showsLoading(hasSnapshot: Bool, isEnabled: Bool) -> Bool {
        !hasSnapshot && isEnabled
    }

    /// Whether a card with no windows says so. A failed refresh has its own banner that explains the card, so the note
    /// would contradict it.
    static func showsNoWindowsNote(status: SnapshotStatus?) -> Bool {
        status?.isOK ?? true
    }

    /// Whether the card shows its forecast footer. A failed refresh keeps the windows of its last success, but a forecast
    /// computed from that stale reading would describe a pace the agent may no longer keep, so the footer is hidden. A
    /// paused agent is not read, so its last reading is no basis for a forecast either.
    static func showsForecastFooter(status: SnapshotStatus?, isEnabled: Bool) -> Bool {
        isEnabled && (status?.isOK ?? true)
    }

    /// Whether a paused agent with no reading yet shows the line that explains it. A paused agent is never read, so its
    /// body says why it is empty rather than being left blank.
    static func showsPausedNote(hasSnapshot: Bool, isEnabled: Bool) -> Bool {
        !hasSnapshot && !isEnabled
    }

    /// The most a card with no windows lists in place of its note: the facts an agent such as OpenCode reports.
    static let maximumEmptyCardFacts = 4

    /// The facts a card with no windows lists, in the order the provider reports them, at most `maximumEmptyCardFacts`.
    /// They appear only for a reading that is ok: a failed refresh is explained by its banner, as the note is.
    static func emptyCardFacts(_ facts: [UsageFact], status: SnapshotStatus?) -> [UsageFact] {
        guard status?.isOK ?? true else { return [] }
        return Array(facts.prefix(maximumEmptyCardFacts))
    }

    /// The window the card’s forecast describes: the most constrained one with a current reading. A window without one has
    /// no pace to forecast, so it is left out.
    static func forecastWindow(_ windows: [QuotaWindow]) -> QuotaWindow? {
        WindowRanking.mostConstrained(windows.filter(\.hasCurrentReading))
    }

    /// A group name counts only when it contains something other than whitespace, as `WindowRanking` treats it.
    private static func hasLabel(_ group: String?) -> Bool {
        guard let group else { return false }
        return !group.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
