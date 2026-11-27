import Foundation
import CupoCore

/// One usage window as a Codex response reported it, before classification.
struct CodexWindowReport: Equatable {
    /// Percentage used, as the response gives it (`0...100`; `QuotaWindow` clamps the fraction).
    var usedPercent: Double
    /// Window length in seconds, or `nil` when the response reported no usable length.
    var lengthSeconds: Double?
    var resetsAt: Date?
}

/// Classifies Codex windows by their length in seconds. A response’s primary and secondary slots carry no meaning
/// of their own: a plan may report its weekly window as the primary one.
enum CodexWindowClassifier {
    static let fiveHourSeconds: Double = StandardWindow.fiveHour.duration
    static let weeklySeconds: Double = StandardWindow.weekly.duration
    static let dailySeconds: Double = StandardWindow.daily.duration

    /// How far the reset of an unused window may differ from exactly one window after `now` and still mean that the
    /// window has not started. The service computes that reset when it answers, so it is not exact.
    static let notStartedTolerance: Double = 60

    /// A classified window, and whether the response stated its length or the slot supplied it.
    private struct Classified {
        var window: QuotaWindow
        var lengthStated: Bool
    }

    /// The windows of one response, classified and ordered by kind.
    ///
    /// A window without a usable length takes the length its slot usually has: five hours for primary, a week for
    /// secondary. When two windows classify to the same id, a window whose length the response stated replaces one
    /// whose length was only assumed, because the stated length is the reported fact. Otherwise the first one wins,
    /// so no id appears twice.
    static func windows(primary: CodexWindowReport?, secondary: CodexWindowReport?, now: Date) -> [QuotaWindow] {
        let reported = [
            primary.map { classified($0, defaultLength: fiveHourSeconds, now: now) },
            secondary.map { classified($0, defaultLength: weeklySeconds, now: now) },
        ].compactMap { $0 }
        var unique: [Classified] = []
        for candidate in reported {
            guard let index = unique.firstIndex(where: { $0.window.id == candidate.window.id }) else {
                unique.append(candidate)
                continue
            }
            if candidate.lengthStated && !unique[index].lengthStated {
                unique[index] = candidate
            }
        }
        return unique.enumerated()
            .sorted { ($0.element.window.kind.sortRank, $0.offset) < ($1.element.window.kind.sortRank, $1.offset) }
            .map(\.element.window)
    }

    private static func classified(_ report: CodexWindowReport, defaultLength: Double, now: Date) -> Classified {
        Classified(window: window(report, defaultLength: defaultLength, now: now), lengthStated: report.lengthSeconds != nil)
    }

    /// The window for one report. The three standard lengths get their standard identity; any other length is custom.
    /// A window that has not started has no reset time and says so in its note (see `hasNotStarted`).
    static func window(_ report: CodexWindowReport, defaultLength: Double, now: Date) -> QuotaWindow {
        let length = report.lengthSeconds ?? defaultLength
        var result = identifiedWindow(report, length: length)
        if hasNotStarted(usedPercent: report.usedPercent, resetsAt: report.resetsAt, length: length, now: now) {
            result.resetsAt = nil
            result.note = WindowNotes.notStarted
        }
        return result
    }

    /// `true` for a window with nothing used whose reset lies one whole window after `now`. Codex reports such a window
    /// with a reset that moves with every refresh, because the window only starts with the next request. That instant
    /// is not a reset time, so it must not be shown as one.
    static func hasNotStarted(usedPercent: Double, resetsAt: Date?, length: Double, now: Date) -> Bool {
        guard usedPercent <= 0, let resetsAt else { return false }
        return abs(resetsAt.timeIntervalSince(now) - length) <= notStartedTolerance
    }

    /// The window identity, kind, title and reading of one report, before the not-started rule applies.
    private static func identifiedWindow(_ report: CodexWindowReport, length: Double) -> QuotaWindow {
        let used = report.usedPercent / 100
        switch length {
        case fiveHourSeconds:
            return standard(.fiveHour, used: used, resetsAt: report.resetsAt, length: length)
        case weeklySeconds:
            return standard(.weekly, used: used, resetsAt: report.resetsAt, length: length)
        case dailySeconds:
            return standard(.daily, used: used, resetsAt: report.resetsAt, length: length)
        default:
            return QuotaWindow(
                id: "window_" + String(format: "%.0f", length.rounded()), kind: .custom,
                title: customTitle(seconds: length), usedFraction: used,
                resetsAt: report.resetsAt, duration: length
            )
        }
    }

    /// A window of one of the standard lengths, with that window’s identity.
    private static func standard(_ window: StandardWindow, used: Double, resetsAt: Date?, length: Double) -> QuotaWindow {
        QuotaWindow(id: window.id, kind: window.kind, title: window.title,
                    usedFraction: used, resetsAt: resetsAt, duration: length)
    }

    /// `2-day window` when the length is a whole number of days, otherwise `<n>-hour window`.
    static func customTitle(seconds: Double) -> String {
        if seconds.truncatingRemainder(dividingBy: dailySeconds) == 0 {
            let days = CodexMappingSupport.formatted(seconds / dailySeconds)
            return String(localized: "\(days)-day window")
        }
        let hours = CodexMappingSupport.formatted(seconds / 3_600)
        return String(localized: "\(hours)-hour window")
    }
}
