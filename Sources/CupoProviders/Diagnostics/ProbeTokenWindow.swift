import Foundation

/// The three intervals that the token probe counts, each ending now, in the order the report prints them.
enum ProbeTokenWindow: CaseIterable, Sendable {
    /// The last five hours.
    case fiveHours
    /// The last 24 hours.
    case day
    /// The last seven days.
    case week

    /// The heading of the interval in the text report.
    var label: String {
        switch self {
        case .fiveHours: return "Last 5 hours"
        case .day: return "Last 24 hours"
        case .week: return "Last 7 days"
        }
    }

    /// The name of the interval in the JSON report.
    var jsonName: String {
        switch self {
        case .fiveHours: return "last5Hours"
        case .day: return "last24Hours"
        case .week: return "last7Days"
        }
    }

    /// The length of the interval in seconds.
    var length: TimeInterval {
        switch self {
        case .fiveHours: return 5 * 3600
        case .day: return 24 * 3600
        case .week: return 7 * 24 * 3600
        }
    }

    /// The intervals of every case, in `allCases` order, each ending at `now`.
    static func intervals(endingAt now: Date) -> [DateInterval] {
        allCases.map { DateInterval(start: now.addingTimeInterval(-$0.length), end: now) }
    }
}
