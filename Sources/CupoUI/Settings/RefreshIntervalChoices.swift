import Foundation
import CupoCore

/// The refresh intervals offered in Settings, and the one closest to a stored value.
enum RefreshIntervalChoices {
    /// "1 minute", "2 minutes", … for an interval in seconds.
    static func label(seconds: Int) -> String {
        let minutes = seconds / 60
        return minutes == 1 ? String(localized: "1 minute") : String(localized: "\(minutes) minutes")
    }

    /// The offered interval closest to `seconds`. A value read from an edited file may sit between two choices; the
    /// smaller choice wins a tie.
    static func nearest(to seconds: Int) -> Int {
        AppSettings.allowedRefreshIntervals.min { abs($0 - seconds) < abs($1 - seconds) }
            ?? AppSettings.defaultRefreshInterval
    }
}
