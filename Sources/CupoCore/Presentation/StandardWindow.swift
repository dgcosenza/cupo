import Foundation

/// The four standard usage windows and the identity every provider gives them (docs/PROVIDERS.md). Every mapper and
/// the manual-agent defaults take the id, kind, title and length from here, so one window reads the same everywhere.
public enum StandardWindow: CaseIterable, Sendable {
    case fiveHour
    case weekly
    case daily
    case monthly

    /// The window identifier, such as `five_hour`.
    public var id: String {
        switch self {
        case .fiveHour: return "five_hour"
        case .weekly: return "weekly"
        case .daily: return "daily"
        case .monthly: return "monthly"
        }
    }

    /// The window kind.
    public var kind: WindowKind {
        switch self {
        case .fiveHour: return .fiveHour
        case .weekly: return .weekly
        case .daily: return .daily
        case .monthly: return .monthly
        }
    }

    /// The English title, built with `String(localized:)`, such as "5-hour window".
    public var title: String {
        switch self {
        case .fiveHour: return String(localized: "5-hour window")
        case .weekly: return String(localized: "Weekly")
        case .daily: return String(localized: "Daily")
        case .monthly: return String(localized: "Monthly")
        }
    }

    /// The length of the window in seconds: 18 000, 604 800, 86 400 or 2 592 000.
    public var duration: TimeInterval {
        switch self {
        case .fiveHour: return 18_000
        case .weekly: return 604_800
        case .daily: return 86_400
        case .monthly: return 2_592_000
        }
    }
}

/// The notes a window carries when a provider has nothing more specific to say. Shared, so each sentence exists once.
public enum WindowNotes {
    /// A window that has not started: no reset time yet and nothing used. Its clock starts with the next request.
    public static var notStarted: String { String(localized: "Starts with your next request") }
    /// A limit that does not apply right now.
    public static var disabled: String { String(localized: "Not applicable right now") }
    /// A hand-maintained window whose usage the user has not entered yet.
    public static var notEntered: String { String(localized: "Not entered yet") }
    /// A hand-maintained window whose last entry belongs to an earlier period: it has reset since.
    public static var notUpdatedSinceReset: String { String(localized: "Not updated since the last reset") }
}
