import Foundation
import CupoCore

/// The clock formats offered in Settings, with their examples and the live example beneath the picker. Every example is
/// rendered from one fixed sample time, so the wording never depends on the moment the window is opened.
enum ClockFormatChoices {
    /// The picker label of a format. The 12-hour and 24-hour labels show the clock they produce, written in `base`, which
    /// the Settings window passes as the user’s display locale.
    static func title(for format: ClockFormat, base: Locale) -> String {
        switch format {
        case .system:
            return String(localized: "System default")
        case .twelveHour:
            let example = ClockSample.clock(in: format.locale(from: base))
            return String(localized: "12-hour (\(example))")
        case .twentyFourHour:
            let example = ClockSample.clock(in: format.locale(from: base))
            return String(localized: "24-hour (\(example))")
        }
    }

    /// The live example under the picker: "Resets Today 17:49" in the given display locale.
    static func caption(locale: Locale) -> String {
        let calendar = ClockSample.calendar
        let reset = ResetDescriber.absolute(
            ClockSample.reset(in: calendar),
            now: ClockSample.now(in: calendar),
            calendar: calendar,
            locale: locale
        )
        return String(localized: "Resets \(reset)")
    }
}

/// A fixed instant in the user’s time zone, used for every clock example so that the examples stay the same from one
/// opening of Settings to the next.
enum ClockSample {
    /// The Gregorian calendar in the user’s time zone, which the sample times are built in.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// 17:49 on a fixed day.
    static func reset(in calendar: Calendar) -> Date {
        date(hour: 17, minute: 49, in: calendar)
    }

    /// 09:00 on the same day, so the reset reads as "Today".
    static func now(in calendar: Calendar) -> Date {
        date(hour: 9, minute: 0, in: calendar)
    }

    /// The clock part of the sample reset, such as "5:49 PM" or "17:49", written in `locale`.
    static func clock(in locale: Locale) -> String {
        let calendar = self.calendar
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "jm", options: 0, locale: locale) ?? "HH:mm"
        return formatter.string(from: reset(in: calendar))
    }

    private static func date(hour: Int, minute: Int, in calendar: Calendar) -> Date {
        let components = DateComponents(year: 2026, month: 10, day: 11, hour: hour, minute: minute)
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }
}
