import Foundation

/// Usage curves for the demo windows: samples across each window’s current period, ending at its current reading.
enum DemoHistory {
    /// Samples per window, spread evenly from the start of the period to the reading.
    private static let samplesPerWindow = 120
    /// Usage climbs slowly at first and faster later, like a working day rather than a steady drip.
    private static let curveExponent = 1.4

    /// The samples of every enabled window of `account` with a known reset and a current reading, oldest first. A window
    /// the user has not entered has no samples: its zeros are stand-ins, not readings.
    /// Samples stop at the reading’s own age, so a cached or unreachable reading does not claim newer data than it has.
    static func points(for account: DemoCatalog.Account, now: Date) -> [HistoryPoint] {
        let end = now.addingTimeInterval(-DemoCatalog.readingAge(account))
        return account.windows.flatMap { spec -> [HistoryPoint] in
            guard !spec.isDisabled, spec.reading == .current, let resetIn = spec.resetsIn else { return [] }
            let resetsAt = now.addingTimeInterval(resetIn)
            let start = resetsAt.addingTimeInterval(-DemoCatalog.duration(of: spec, now: now))
            let span = end.timeIntervalSince(start)
            guard span > 0 else { return [] }
            return (0..<samplesPerWindow).map { index in
                // The last sample falls on the reading, so each curve ends at the number the header shows.
                let progress = Double(index) / Double(samplesPerWindow - 1)
                return HistoryPoint(
                    windowID: spec.id,
                    timestamp: start.addingTimeInterval(span * progress),
                    usedFraction: spec.usedFraction * pow(progress, curveExponent),
                    resetsAt: resetsAt
                )
            }
        }
        .sorted { $0.timestamp < $1.timestamp }
    }
}
