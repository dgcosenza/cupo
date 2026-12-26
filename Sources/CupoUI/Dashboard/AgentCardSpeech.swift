import Foundation
import CupoCore

/// The clock time of a reset, written by the user’s clock format: "3:40 PM" or "15:40", without a date. The sentences that
/// use it keep the words around it localizable.
@MainActor
enum ClockTimeText {
    /// The clock time of `date` in `locale`, read in the time zone of `calendar`.
    static func make(_ date: Date, locale: Locale, calendar: Calendar = .current) -> String {
        formatter(locale: locale, calendar: calendar).string(from: date)
    }

    private struct FormatterKey: Hashable {
        let localeIdentifier: String
        let hourCycleCode: UInt8
        let calendarIdentifier: Calendar.Identifier
        let timeZoneIdentifier: String
    }

    private static func hourCycleCode(_ cycle: Locale.HourCycle) -> UInt8 {
        switch cycle {
        case .zeroToEleven: return 1
        case .oneToTwelve: return 2
        case .zeroToTwentyThree: return 3
        case .oneToTwentyFour: return 4
        @unknown default: return 0
        }
    }

    /// The formatters made so far. Creating one costs far more than using it, and the Overview writes every card’s clock
    /// time on each of its redraws, so each combination of locale, hour cycle and calendar is made once. The type is
    /// main-actor isolated, so its cache is read and written on the main actor only.
    private static var formatters: [FormatterKey: DateFormatter] = [:]

    /// The formatter for `locale` and `calendar`, made on first use. Call only from the main actor.
    private static func formatter(locale: Locale, calendar: Calendar) -> DateFormatter {
        let key = FormatterKey(
            localeIdentifier: locale.identifier,
            hourCycleCode: hourCycleCode(locale.hourCycle),
            calendarIdentifier: calendar.identifier,
            timeZoneIdentifier: calendar.timeZone.identifier
        )
        if let cached = formatters[key] {
            return cached
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "jm", options: 0, locale: locale) ?? "HH:mm"
        formatters[key] = formatter
        return formatter
    }
}

/// The sentence VoiceOver reads for an agent’s card on the Overview. A card names the agent, its plan and its status, then
/// each window with its countdown and the clock time of its reset, so that the clock time is spoken as well as the countdown.
enum AgentCardSpeech {
    /// One window as the card speaks it.
    struct Window: Equatable {
        /// The window’s own sentence, such as "5-hour window, 78 percent left, resets in 4 hours 5 minutes".
        let label: String
        /// The clock time of the reset, such as "5:49 PM"; `nil` when the reset is unknown or the window is disabled.
        let clockTime: String?
    }

    /// The card’s sentence: the name, the subtitle, the plan and the status when there is one, then each window. A window
    /// whose reset time is known is followed by "resets at" and its clock time.
    static func make(name: String, subtitle: String, plan: String?, status: String?, windows: [Window]) -> String {
        var parts = [name, subtitle]
        if let plan, !plan.isEmpty {
            parts.append(String(localized: "\(plan) plan"))
        }
        if let status, !status.isEmpty {
            parts.append(status)
        }
        for window in windows {
            parts.append(window.label)
            if let clockTime = window.clockTime {
                parts.append(String(localized: "resets at \(clockTime)"))
            }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
