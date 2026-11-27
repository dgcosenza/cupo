import Foundation
import CupoCore

/// Maps the quota groups of the Antigravity CLI’s `/usage` document to a `ProviderReading`. Pure: no I/O, no clock other than `now`.
enum AntigravityUsageMapper {
    /// Length of the 5-hour window, in seconds.
    static let fiveHourDuration: TimeInterval = StandardWindow.fiveHour.duration
    /// Length of the weekly window, in seconds.
    static let weeklyDuration: TimeInterval = StandardWindow.weekly.duration
    /// How far an unused window’s reset may differ from `now` plus the window’s length and still mean "not started". The CLI computes
    /// that reset itself, so it is not exact.
    static let notStartedTolerance: TimeInterval = 120
    /// A `remaining_fraction` at or above this counts as unused, which absorbs rounding in the CLI’s answer.
    static let unusedThreshold = 0.9999
    /// Start of a group description that lists its models, such as `Models within this group: A, B`.
    static let modelsPrefix = "Models within this group: "

    /// The reading for a parsed `/usage` document. Throws `unavailable` when no bucket yields a window.
    static func reading(from document: JSONValue, now: Date) throws -> ProviderReading {
        var windows: [QuotaWindow] = []
        var facts: [UsageFact] = []
        for group in document["command"]["data"]["groups"].arrayValue ?? [] {
            let groupName = group["name"].nonBlankText
            for bucket in group["buckets"].arrayValue ?? [] {
                if let window = window(from: bucket, groupName: groupName, now: now) {
                    windows.append(window)
                }
            }
            if let fact = fact(from: group, groupName: groupName) {
                facts.append(fact)
            }
        }
        guard !windows.isEmpty else {
            throw ProviderError.unavailable(AntigravityMessages.noQuota)
        }
        return ProviderReading(windows: windows, facts: facts, source: .cliBridge)
    }

    /// The window one bucket describes, or `nil` when the bucket has no numeric `remaining_fraction`.
    private static func window(from bucket: JSONValue, groupName: String?, now: Date) -> QuotaWindow? {
        guard let remaining = bucket["remaining_fraction"].doubleValue else { return nil }
        let windowName = bucket["window"].stringValue ?? ""
        let id = bucket["id"].nonBlankText ?? "\(groupName ?? "")-\(windowName)"
        let shape = shape(forWindow: windowName, name: bucket["name"].nonBlankText ?? id)
        var resetsAt = FlexibleDateParser.date(from: bucket["reset_time"])
        let isDisabled = bucket["disabled"].boolValue == true
        var note: String?
        if isDisabled {
            // A limit that does not apply is not also a window that has not started, so only the disabled note is shown.
            note = WindowNotes.disabled
        } else if hasNotStarted(kind: shape.kind, remaining: remaining, resetsAt: resetsAt, now: now) {
            resetsAt = nil
            note = WindowNotes.notStarted
        }
        return QuotaWindow(
            id: id,
            kind: shape.kind,
            title: shape.title,
            group: groupName,
            usedFraction: 1 - remaining,
            resetsAt: resetsAt,
            duration: shape.duration,
            isDisabled: isDisabled,
            note: note
        )
    }

    /// `true` for an unused window whose reset is one whole window away from `now`, within tolerance. The CLI reports exactly that for a
    /// window that has not started: the fixture’s unused 5-hour bucket resets at `now + 5 h`. The weekly window follows the same rule,
    /// as the Codex mapper does for its weekly window. No fixture has an unused weekly bucket, so that part rests on the 5-hour evidence.
    private static func hasNotStarted(kind: WindowKind, remaining: Double, resetsAt: Date?, now: Date) -> Bool {
        guard remaining >= unusedThreshold, let resetsAt, let length = notStartedLength(of: kind) else { return false }
        return abs(resetsAt.timeIntervalSince(now) - length) <= notStartedTolerance
    }

    /// The length of a window that can be reported as not started, or `nil` for a kind that cannot.
    private static func notStartedLength(of kind: WindowKind) -> TimeInterval? {
        switch kind {
        case .fiveHour: return fiveHourDuration
        case .weekly: return weeklyDuration
        case .daily, .monthly, .custom: return nil
        }
    }

    /// The kind, title and length of a window, from the CLI’s `window` value. A window Cupo does not know keeps the bucket’s own name.
    private static func shape(forWindow window: String, name: String) -> (kind: WindowKind, title: String, duration: TimeInterval?) {
        switch window {
        case "5h": return (StandardWindow.fiveHour.kind, StandardWindow.fiveHour.title, StandardWindow.fiveHour.duration)
        case "weekly": return (StandardWindow.weekly.kind, StandardWindow.weekly.title, StandardWindow.weekly.duration)
        case "daily": return (StandardWindow.daily.kind, StandardWindow.daily.title, StandardWindow.daily.duration)
        default: return (.custom, name, nil)
        }
    }

    /// The fact that a group’s `Models within this group: A, B` description gives, or `nil` for any other description.
    private static func fact(from group: JSONValue, groupName: String?) -> UsageFact? {
        guard let groupName, let summary = group["description"].stringValue, summary.hasPrefix(modelsPrefix) else {
            return nil
        }
        let models = summary.dropFirst(modelsPrefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !models.isEmpty else { return nil }
        return UsageFact(label: groupName, value: models)
    }
}
