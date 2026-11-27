import Foundation

/// The instant a reset is shown at (E4.6). Providers answer instants such as 17:39:59.68, which the official apps show as
/// "5:40 PM"; a formatter that truncated the seconds would show "5:39 PM". Every clock time and every countdown of a reset
/// is therefore computed from this rounded instant, so that the two always agree.
public enum ResetInstant {
    /// `date` rounded to the nearest whole minute. A half minute rounds up, so 17:39:30.0 becomes 17:40:00.
    /// A date that is not finite is returned unchanged.
    public static func rounded(_ date: Date) -> Date {
        let seconds = date.timeIntervalSince1970
        guard seconds.isFinite else { return date }
        return Date(timeIntervalSince1970: (seconds / 60).rounded() * 60)
    }
}
