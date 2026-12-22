import Foundation

/// Decides which usage samples to store after a successful reading.
public enum HistoryRecorder {
    /// Usage moved by at least this fraction since the last sample makes a new sample worthwhile.
    private static let usageChangeThreshold = 0.001
    /// Fractions are binary approximations, so a change of exactly `usageChangeThreshold` can compute a few
    /// billionths below it. The tolerance keeps such a change on the side of the threshold it belongs to.
    private static let comparisonTolerance = 1e-9
    /// Samples are never more than this far apart, even when usage is flat.
    private static let maximumSampleInterval: TimeInterval = 30 * 60

    /// The samples to append for one reading, one per enabled window that needs one.
    ///
    /// A window gets a sample when it has no earlier sample, its usage changed by at least 0.001, its reset
    /// time changed, or 30 minutes passed since its last sample. The previous samples may be in any order.
    /// A window without a current reading gets none, because its zero is a stand-in, not a reading.
    public static func pointsToRecord(previous: [HistoryPoint], windows: [QuotaWindow], now: Date) -> [HistoryPoint] {
        var latest: [String: HistoryPoint] = [:]
        for point in previous {
            if let existing = latest[point.windowID], existing.timestamp >= point.timestamp { continue }
            latest[point.windowID] = point
        }

        var recorded: [HistoryPoint] = []
        for window in windows where WindowRanking.reportsUsage(window) {
            if let last = latest[window.id] {
                guard now >= last.timestamp, needsSample(window, after: last, now: now) else { continue }
            }
            let point = HistoryPoint(windowID: window.id, timestamp: now,
                                     usedFraction: window.usedFraction, resetsAt: window.resetsAt)
            recorded.append(point)
            // Later duplicates of the same window id in this reading compare against this sample.
            latest[window.id] = point
        }
        return recorded
    }

    private static func needsSample(_ window: QuotaWindow, after last: HistoryPoint, now: Date) -> Bool {
        abs(window.usedFraction - last.usedFraction) + comparisonTolerance >= usageChangeThreshold
            || !resetInstantsMatch(window.resetsAt, last.resetsAt)
            || now.timeIntervalSince(last.timestamp) >= maximumSampleInterval
    }

    /// Resets are compared at the minute precision the interface shows. A provider that computes a reset as
    /// `now + reset_after_seconds` gives an instant with a slightly different sub-second part on every reading;
    /// recording a sample for each of those jitters would fill the history with points that say nothing new.
    private static func resetInstantsMatch(_ first: Date?, _ second: Date?) -> Bool {
        switch (first, second) {
        case (nil, nil):
            return true
        case let (first?, second?):
            return ResetInstant.rounded(first) == ResetInstant.rounded(second)
        default:
            return false
        }
    }
}
