import Foundation
import Testing
@testable import CupoCore

@Suite struct ResetDescriberTests {
    /// Sunday 11 October 2026, 15:00 in Buenos Aires.
    private let now = PinnedFormatting.date(2026, 10, 11, 15, 0)

    private func absolute(
        _ date: Date,
        now: Date? = nil,
        locale: Locale = PinnedFormatting.locale,
        calendar: Calendar = PinnedFormatting.calendar
    ) -> String {
        ResetDescriber.absolute(date, now: now ?? self.now, calendar: calendar, locale: locale)
    }

    @Test func aTimeOnTheSameDayIsToday() {
        #expect(absolute(PinnedFormatting.date(2026, 10, 11, 17, 49)) == "Today 17:49")
        #expect(absolute(PinnedFormatting.date(2026, 10, 11, 0, 5)) == "Today 00:05")
    }

    @Test func aTimeOnTheNextCalendarDayIsTomorrow() {
        #expect(absolute(PinnedFormatting.date(2026, 10, 12, 9, 0)) == "Tomorrow 09:00")
        // Midnight separates the two days even when the gap is only two minutes.
        let lateEvening = PinnedFormatting.date(2026, 10, 11, 23, 59)
        #expect(absolute(PinnedFormatting.date(2026, 10, 12, 0, 1), now: lateEvening) == "Tomorrow 00:01")
        #expect(absolute(PinnedFormatting.date(2026, 10, 11, 0, 1), now: lateEvening) == "Today 00:01")
    }

    @Test func aDayWithinTheNextSixNamesTheWeekday() {
        // Tuesday, two days ahead.
        #expect(absolute(PinnedFormatting.date(2026, 10, 13, 4, 59)) == "Tuesday 04:59")
        // Saturday, six days ahead.
        #expect(absolute(PinnedFormatting.date(2026, 10, 17, 12, 30)) == "Saturday 12:30")
    }

    @Test func aDaySevenOrMoreAheadNamesTheDayAndMonth() {
        #expect(absolute(PinnedFormatting.date(2026, 10, 18, 4, 59)) == "18 Oct 04:59")
    }

    @Test func aPastDayNamesTheDayAndMonth() {
        #expect(absolute(PinnedFormatting.date(2026, 10, 10, 20, 0)) == "10 Oct 20:00")
    }

    @Test func clockTimesFollowTheCalendarsTimeZone() {
        // One instant, 20:30 UTC, which is 17:30 in Buenos Aires. "now" is 12:00 UTC on the same day.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let instant = PinnedFormatting.date(2026, 10, 11, 17, 30)
        let nowInstant = PinnedFormatting.date(2026, 10, 11, 9, 0)
        #expect(ResetDescriber.absolute(instant, now: nowInstant, calendar: PinnedFormatting.calendar,
                                        locale: PinnedFormatting.locale) == "Today 17:30")
        #expect(ResetDescriber.absolute(instant, now: nowInstant, calendar: utc,
                                        locale: PinnedFormatting.locale) == "Today 20:30")
    }

    @Test func aTwelveHourLocaleGetsAMeridiem() {
        // en_US uses a 12-hour clock; the spacing before "PM" may be a special space, so only the parts are compared.
        let text = absolute(PinnedFormatting.date(2026, 10, 11, 17, 49), locale: Locale(identifier: "en_US"))
        #expect(text.hasPrefix("Today 5:49"))
        #expect(text.hasSuffix("PM"))
    }

    @Test func aTwentyFourHourChoiceWritesTheClockInTwentyFourHours() {
        // The locale a 24-hour setting produces, from an English system locale.
        let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_US"))
        #expect(absolute(PinnedFormatting.date(2026, 10, 11, 17, 49), locale: locale) == "Today 17:49")
    }

    @Test func aTwelveHourChoiceWritesTheDayPeriodInEnglishOnASpanishSystem() {
        // The same instant as above, read with a 12-hour setting on a Spanish system locale. The UI is English-only, so
        // the locale supplies the hour cycle and the day period is English as well.
        let locale = ClockFormat.twelveHour.locale(from: Locale(identifier: "es_AR"))
        let text = absolute(PinnedFormatting.date(2026, 10, 11, 17, 49), locale: locale)
        #expect(text.hasPrefix("Today 5:49"))
        #expect(text.hasSuffix("PM"), "\(text)")
        #expect(!text.contains("p. m."), "\(text)")
    }

    @Test func dayAndMonthNamesStayInEnglishWhateverTheSystemLocale() {
        // Wednesday 14 October is three days ahead, and 18 October is a week ahead. The 24-hour choice is pinned so the
        // expected clock does not depend on which hour cycle the locale prefers.
        let wednesday = PinnedFormatting.date(2026, 10, 14, 4, 59)
        let later = PinnedFormatting.date(2026, 10, 18, 4, 59)
        for identifier in ["es_AR", "de_DE", "fr_FR"] {
            let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: identifier))
            #expect(absolute(wednesday, locale: locale) == "Wednesday 04:59", "\(identifier)")
            #expect(absolute(later, locale: locale) == "18 Oct 04:59", "\(identifier)")
        }
    }

    @Test func aTwelveHourClockInASpanishLocaleReadsAsItWouldInEnglish() {
        let locale = ClockFormat.twelveHour.locale(from: Locale(identifier: "es_AR"))
        let wednesday = PinnedFormatting.date(2026, 10, 14, 4, 59)
        #expect(absolute(wednesday, locale: locale) == "Wednesday 4:59 AM")
    }

    @Test func theSameInstantReadsDifferentlyForEachChoice() {
        let instant = PinnedFormatting.date(2026, 10, 11, 17, 49)
        let twentyFour = absolute(instant, locale: ClockFormat.twentyFourHour.locale(from: Locale(identifier: "es_AR")))
        let twelve = absolute(instant, locale: ClockFormat.twelveHour.locale(from: Locale(identifier: "es_AR")))
        #expect(twentyFour == "Today 17:49")
        #expect(twelve != twentyFour)
        #expect(twelve.hasPrefix("Today 5:49"))
    }

    @Test func theSettingsLocaleCarriesTheChosenHourCycle() {
        var settings = AppSettings()
        settings.clockFormat = .twentyFourHour
        #expect(settings.displayLocale.hourCycle == .zeroToTwentyThree)
        #expect(absolute(PinnedFormatting.date(2026, 10, 11, 17, 49), locale: settings.displayLocale) == "Today 17:49")

        settings.clockFormat = .twelveHour
        #expect(settings.displayLocale.hourCycle == .oneToTwelve)
        #expect(absolute(PinnedFormatting.date(2026, 10, 11, 17, 49), locale: settings.displayLocale).hasPrefix("Today 5:49"))
    }

    @Test func theHourChoiceIsHonouredForBritishEnglishToo() {
        let instant = PinnedFormatting.date(2026, 10, 11, 17, 49)
        let twentyFour = absolute(instant, locale: ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_GB")))
        let twelve = absolute(instant, locale: ClockFormat.twelveHour.locale(from: Locale(identifier: "en_GB")))
        #expect(twentyFour == "Today 17:49")
        #expect(twelve.hasPrefix("Today 5:49"))
        #expect(twelve.lowercased().hasSuffix("pm"), "\(twelve)")
    }

    @Test func lineForADisabledWindowSaysNotApplicable() {
        let window = PresentationFixture.window(used: 0.5, resetsAt: now.addingTimeInterval(14_700), disabled: true)
        #expect(ResetDescriber.line(for: window, now: now) == "Not applicable right now")
    }

    @Test func lineForAKnownResetGivesTheCountdown() {
        let window = PresentationFixture.window(used: 0.5, resetsAt: now.addingTimeInterval(14_700))
        #expect(ResetDescriber.line(for: window, now: now) == "Resets in 4h 05m")
    }

    @Test func lineForAnUnstartedWindowWaitsForTheNextRequest() {
        let unused = PresentationFixture.window(used: 0, resetsAt: nil)
        #expect(ResetDescriber.line(for: unused, now: now) == "Starts with your next request")
    }

    @Test func lineForAnUnknownResetWithUsageSaysUnknown() {
        let used = PresentationFixture.window(used: 0.2, resetsAt: nil)
        #expect(ResetDescriber.line(for: used, now: now) == "Reset time unknown")
    }

    @Test func lineForAResetThatIsNotInTheFutureSaysResetsNow() {
        let atNow = PresentationFixture.window(used: 0.5, resetsAt: now)
        #expect(ResetDescriber.line(for: atNow, now: now) == "Resets now")
        let past = PresentationFixture.window(used: 0.5, resetsAt: now.addingTimeInterval(-60))
        #expect(ResetDescriber.line(for: past, now: now) == "Resets now")
    }

    @Test func aNotANumberUsageCountsAsUnused() {
        var window = PresentationFixture.window(used: 0, resetsAt: nil)
        window.usedFraction = .nan
        #expect(ResetDescriber.line(for: window, now: now) == "Starts with your next request")
    }

    /// The London calendar. Its clocks go forward on Sunday 29 March 2026 at 01:00 UTC.
    private static let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        calendar.locale = PinnedFormatting.locale
        return calendar
    }()

    private func londonDate(month: Int, day: Int, hour: Int, minute: Int) -> Date {
        let parts = DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)
        guard let date = Self.london.date(from: parts) else {
            preconditionFailure("The London test date \(month)/\(day) does not exist.")
        }
        return date
    }

    @Test func tomorrowIsJudgedByCalendarDaysAcrossTheSpringClockChange() {
        // Saturday 28 March at 23:30 GMT, and Sunday 29 March at 10:00 BST, the day the clocks go forward.
        let londonNow = londonDate(month: 3, day: 28, hour: 23, minute: 30)
        let target = londonDate(month: 3, day: 29, hour: 10, minute: 0)
        #expect(ResetDescriber.absolute(target, now: londonNow, calendar: Self.london, locale: PinnedFormatting.locale)
                == "Tomorrow 10:00")
    }

    @Test func dayCountsIgnoreTheLengthOfTheDayAcrossTheClockChange() {
        // Saturday 28 March at 23:00 GMT is 24.5 real hours before Monday 30 March at 00:30 BST, because the
        // clocks skip an hour on Sunday. Counting calendar days, not 24-hour periods, puts the reset on Monday.
        let londonNow = londonDate(month: 3, day: 28, hour: 23, minute: 0)
        let target = londonDate(month: 3, day: 30, hour: 0, minute: 30)
        #expect(ResetDescriber.absolute(target, now: londonNow, calendar: Self.london, locale: PinnedFormatting.locale)
                == "Monday 00:30")
    }
}
