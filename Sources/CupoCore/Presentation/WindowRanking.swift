import Foundation

/// Chooses which windows to highlight and arranges windows for display.
public enum WindowRanking {
    /// Windows that share a label, such as the windows of one model pool of an agent.
    public struct WindowGroup: Sendable, Equatable, Identifiable {
        /// The group label; `nil` for windows without one.
        public var name: String?
        /// The windows of the group, shorter windows first.
        public var windows: [QuotaWindow]
        /// Identifier that is unique among the groups returned together.
        public var id: String
    }

    /// The most used window among the windows that count: not disabled, and with a current reading. Each of the others is
    /// skipped, so an agent none of whose windows counts has no most constrained window. On equal usage the window that
    /// resets sooner wins, a known reset time beats an unknown one, and otherwise the first window given wins.
    public static func mostConstrained(_ windows: [QuotaWindow]) -> QuotaWindow? {
        var best: QuotaWindow?
        for window in windows where reportsUsage(window) {
            if let current = best, !isMoreConstrained(window, than: current) { continue }
            best = window
        }
        return best
    }

    /// The soonest future reset among the windows that count and have some usage, or `nil` when there is none.
    public static func nextReset(_ windows: [QuotaWindow], now: Date) -> QuotaWindow? {
        var best: QuotaWindow?
        var bestReset: Date?
        for window in windows where reportsUsage(window) && window.usedFraction > 0 {
            guard let resetsAt = window.resetsAt, resetsAt > now else { continue }
            if let currentReset = bestReset, currentReset <= resetsAt { continue }
            best = window
            bestReset = resetsAt
        }
        return best
    }

    /// The windows grouped by label: groups in order of first appearance, each group’s windows ordered by kind, shorter first.
    /// Disabled windows are included. Blank labels count as no label.
    public static func grouped(_ windows: [QuotaWindow]) -> [WindowGroup] {
        var order: [String?] = []
        var members: [String?: [QuotaWindow]] = [:]
        for window in windows {
            let name = normalizedGroupName(window.group)
            if members[name] == nil { order.append(name) }
            members[name, default: []].append(window)
        }
        return order.map { name in
            WindowGroup(name: name, windows: sortedByKind(members[name] ?? []), id: groupID(for: name))
        }
    }

    /// `true` when the window reports a usage figure that rankings, summaries, forecasts and notifications may use: it is not
    /// disabled, and its reading belongs to the current period. Any other window is skipped, and its zero means "unknown".
    public static func reportsUsage(_ window: QuotaWindow) -> Bool {
        !window.isDisabled && window.hasCurrentReading
    }

    /// `true` when `lhs` is more constrained than `rhs`: more used, or equally used and resetting sooner.
    static func isMoreConstrained(_ lhs: QuotaWindow, than rhs: QuotaWindow) -> Bool {
        let lhsUsed = FractionMath.clampedUnit(lhs.usedFraction)
        let rhsUsed = FractionMath.clampedUnit(rhs.usedFraction)
        if lhsUsed != rhsUsed { return lhsUsed > rhsUsed }
        guard let lhsReset = lhs.resetsAt else { return false }
        guard let rhsReset = rhs.resetsAt else { return true }
        return lhsReset < rhsReset
    }

    /// Stable sort by kind rank: windows of equal rank keep the order they were given in.
    private static func sortedByKind(_ windows: [QuotaWindow]) -> [QuotaWindow] {
        windows.enumerated()
            .sorted { ($0.element.kind.sortRank, $0.offset) < ($1.element.kind.sortRank, $1.offset) }
            .map(\.element)
    }

    private static func normalizedGroupName(_ raw: String?) -> String? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return raw
    }

    /// The identifier of a group. Labelled groups and the unlabelled group use disjoint prefixes, so they cannot collide.
    private static func groupID(for name: String?) -> String {
        guard let name else { return "ungrouped" }
        return "group:\(name)"
    }
}
