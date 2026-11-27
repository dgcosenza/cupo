import Foundation

/// The rules `FileAppStorage` applies to one account’s history file.
enum HistoryMerge {
    /// The points oldest first. Points with equal timestamps keep the order they arrived in.
    static func sorted(_ points: [HistoryPoint]) -> [HistoryPoint] {
        points.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.timestamp != rhs.element.timestamp {
                    return lhs.element.timestamp < rhs.element.timestamp
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// The stored points plus `points`, without anything older than `retention` before `now`,
    /// oldest first, limited to the newest `cap` points.
    static func merged(stored: [HistoryPoint], appending points: [HistoryPoint], now: Date,
                       retention: TimeInterval, cap: Int) -> [HistoryPoint] {
        let cutoff = now.addingTimeInterval(-retention)
        let retained = (stored + points).filter { $0.timestamp >= cutoff }
        return Array(sorted(retained).suffix(max(0, cap)))
    }
}
