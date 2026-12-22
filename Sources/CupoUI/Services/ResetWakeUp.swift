import Foundation
import CupoCore

/// The moments at which the windows change on their own: their resets. The menu bar label and the Dock badge show the
/// windows as they are at one moment, so they are read again at the next reset, and at no other time, instead of on a
/// timer every 30 seconds.
enum ResetWakeUp {
    /// The first reset after `now` among the windows of `snapshots`, or `nil` when no window resets after `now`. A reset at
    /// or before `now` is not returned: that window has already been read as reset.
    static func next(after now: Date, snapshots: [UUID: UsageSnapshot]) -> Date? {
        var soonest: Date?
        for snapshot in snapshots.values {
            for window in snapshot.windows {
                guard let resetsAt = window.resetsAt, resetsAt > now else { continue }
                if let current = soonest, current <= resetsAt { continue }
                soonest = resetsAt
            }
        }
        return soonest
    }

    /// The longest single sleep chunk (one day), preventing `Duration.seconds` overflow on far-future dates
    /// and ensuring timely wake-up after clock jumps or sleep.
    private static let maximumSleepChunk: TimeInterval = 86_400

    /// Suspends until the clock has reached `date`. A sleep that the system ends early is resumed for the rest of the time, and
    /// a cancelled task returns at once.
    static func sleep(until date: Date) async {
        while !Task.isCancelled {
            let remaining = date.timeIntervalSinceNow
            guard remaining.isFinite, remaining > 0 else { return }
            try? await Task.sleep(for: .seconds(min(remaining, maximumSleepChunk)))
        }
    }
}
