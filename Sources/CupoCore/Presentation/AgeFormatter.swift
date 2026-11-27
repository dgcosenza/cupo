import Foundation

/// Describes how long ago a moment was, in the short relative form used by "last updated" labels.
public enum AgeFormatter {
    /// The clock noise that still counts as "now" in either direction.
    private static let tolerance: TimeInterval = 60

    /// "just now" under a minute, then "2m ago", "3h ago" and "2d ago". A date more than a minute ahead of `now` means the
    /// clock was set back, so the age is unknown and is not reported as fresh.
    public static func string(since date: Date, now: Date) -> String {
        let age = now.timeIntervalSince(date)
        if age < -tolerance {
            return String(localized: "an unknown time ago")
        }
        guard age >= tolerance else { return String(localized: "just now") }
        // Capped so that an absurd date cannot overflow the conversion to Int.
        let minutes = Int(min(age, 1e12) / 60)
        if minutes < 60 { return String(localized: "\(minutes)m ago") }
        let hours = minutes / 60
        if hours < 24 { return String(localized: "\(hours)h ago") }
        return String(localized: "\(hours / 24)d ago")
    }
}
