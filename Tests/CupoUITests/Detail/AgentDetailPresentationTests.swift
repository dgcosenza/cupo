import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Agent detail decisions and sentences")
struct AgentDetailPresentationTests {
    private let now = DetailTestSupport.now

    @Test("A window’s two shares read as one sentence")
    func usedAndLeft() {
        #expect(AgentDetailPresentation.usedAndLeft(usedFraction: 0.22, isDisabled: false) == "22% used · 78% left")
    }

    @Test("An unused window reads from zero to a full remainder")
    func usedAndLeftAtZero() {
        #expect(AgentDetailPresentation.usedAndLeft(usedFraction: 0, isDisabled: false) == "0% used · 100% left")
    }

    @Test("Usage too small or too large to round reads as a bound, never as 0% or 100%")
    func usedAndLeftAtTheEnds() {
        #expect(AgentDetailPresentation.usedAndLeft(usedFraction: 0.001, isDisabled: false) == "<1% used · >99% left")
        #expect(AgentDetailPresentation.usedAndLeft(usedFraction: 0.999, isDisabled: false) == ">99% used · <1% left")
    }

    @Test("A disabled window has no share to read")
    func usedAndLeftForDisabledWindow() {
        #expect(AgentDetailPresentation.usedAndLeft(usedFraction: 0.5, isDisabled: true) == nil)
    }

    @Test("The elapsed caption names the share of the window that has passed")
    func elapsedCaption() {
        #expect(AgentDetailPresentation.elapsedCaption(0.62) == "62% of the window has elapsed")
        #expect(AgentDetailPresentation.elapsedCaption(0) == "0% of the window has elapsed")
    }

    @Test("The account label is hidden by default and trimmed when the user shows it")
    func accountLabel() {
        let snapshot = UsageSnapshot(
            accountID: UUID(),
            fetchedAt: now,
            status: .ok,
            source: .liveAPI,
            accountLabel: "  ana@example.com \n"
        )
        #expect(AgentDetailPresentation.accountLabel(snapshot, hidden: true) == nil)
        #expect(AgentDetailPresentation.accountLabel(snapshot, hidden: false) == "ana@example.com")
    }

    @Test("A blank or missing account label is never shown")
    func blankAccountLabel() {
        let blank = UsageSnapshot(accountID: UUID(), fetchedAt: now, status: .ok, source: .liveAPI, accountLabel: " \n")
        #expect(AgentDetailPresentation.accountLabel(blank, hidden: false) == nil)
        #expect(AgentDetailPresentation.accountLabel(nil, hidden: false) == nil)
    }

    @Test("The notes section appears only when the notes contain text")
    func notesAppearOnlyWithText() {
        #expect(AgentDetailPresentation.showsNotes("") == false)
        #expect(AgentDetailPresentation.showsNotes(" \n\t ") == false)
        #expect(AgentDetailPresentation.showsNotes("Work account, billed monthly.") == true)
    }

    @Test("The facts section appears only when the provider reported facts")
    func factsAppearOnlyWhenPresent() {
        #expect(AgentDetailPresentation.showsFacts([]) == false)
        #expect(AgentDetailPresentation.showsFacts([UsageFact(label: "Reset credits", value: "2 available")]) == true)
    }

    @Test("A disabled window has no forecast and no chart, while an enabled one has both")
    func forecastNeedsAnEnabledWindow() {
        let enabled = DetailTestSupport.window(used: 0.4, resetsAt: now)
        let disabled = DetailTestSupport.window(used: 0.4, resetsAt: now, disabled: true)
        #expect(AgentDetailPresentation.showsForecast(for: enabled) == true)
        #expect(AgentDetailPresentation.showsForecast(for: disabled) == false)
    }

    @Test("Open Usage Page is offered only for a provider that names a page")
    func usagePageOffer() {
        #expect(AgentDetailPresentation.offersUsagePage(AgentIdentity.make(kind: .claudeCode)) == true)
        #expect(AgentDetailPresentation.offersUsagePage(AgentIdentity.make(kind: .antigravity)) == false)
    }

    @Test("Windows are dated by the provider’s timestamp or the last success, and never later than now")
    func readingDate() {
        let cache = UsageSnapshot(accountID: UUID(), fetchedAt: now, dataAsOf: now - 10_800, status: .ok,
                                  source: .localCache)
        #expect(AgentDetailPresentation.readingDate(cache, now: now) == now - 10_800)
        let live = UsageSnapshot(accountID: UUID(), fetchedAt: now, lastSuccessAt: now - 120, status: .ok,
                                 source: .liveAPI)
        #expect(AgentDetailPresentation.readingDate(live, now: now) == now - 120)
        let future = UsageSnapshot(accountID: UUID(), fetchedAt: now, lastSuccessAt: now + 60, status: .ok,
                                   source: .liveAPI)
        #expect(AgentDetailPresentation.readingDate(future, now: now) == now)
        #expect(AgentDetailPresentation.readingDate(nil, now: now) == now)
    }

    @Test("A reset time follows the clock format the user chose: 24-hour shows 17:49")
    func resetTimeTwentyFourHour() {
        let resetsAt = DetailTestSupport.date(2026, 10, 11, 17, 49)
        let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_US"))
        let text = AgentDetailPresentation.resetTime(resetsAt, now: now, locale: locale, calendar: DetailTestSupport.calendar)
        #expect(text == "Today 17:49")
    }

    @Test("A reset time follows the clock format the user chose: 12-hour carries its marker")
    func resetTimeTwelveHour() {
        let resetsAt = DetailTestSupport.date(2026, 10, 11, 17, 49)
        let locale = ClockFormat.twelveHour.locale(from: Locale(identifier: "en_GB"))
        let text = AgentDetailPresentation.resetTime(resetsAt, now: now, locale: locale, calendar: DetailTestSupport.calendar)
        #expect(text.hasPrefix("Today 5:49"))
        #expect(text.lowercased().hasSuffix("pm"))
    }

    @Test("The clock time is read in the calendar’s zone, so the same instant differs between zones")
    func resetTimeFollowsTheCalendarZone() {
        let resetsAt = DetailTestSupport.date(2026, 10, 11, 17, 49)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let locale = ClockFormat.twentyFourHour.locale(from: Locale(identifier: "en_US"))
        // Buenos Aires is UTC-3, so 17:49 there is 20:49 in UTC on the same day.
        let text = AgentDetailPresentation.resetTime(resetsAt, now: now, locale: locale, calendar: utc)
        #expect(text == "Today 20:49")
    }

    @Test("A window that has not started has no history chart, but an enabled started window does")
    func historyChartNeedsAStartedWindow() {
        let notStarted = DetailTestSupport.window(used: 0, resetsAt: nil)
        #expect(AgentDetailPresentation.hasNotStarted(notStarted))
        #expect(AgentDetailPresentation.showsHistoryChart(for: notStarted) == false)

        let started = DetailTestSupport.window(used: 0.4, resetsAt: now.addingTimeInterval(7_200))
        #expect(AgentDetailPresentation.hasNotStarted(started) == false)
        #expect(AgentDetailPresentation.showsHistoryChart(for: started))
    }

    @Test("A window the provider marks as not started by its note has no chart either")
    func notStartedByNote() {
        let noted = QuotaWindow(id: "gemini-5h", kind: .fiveHour, title: "5-hour window", usedFraction: 0,
                                note: "Starts with your next message")
        #expect(AgentDetailPresentation.hasNotStarted(noted))
        #expect(AgentDetailPresentation.showsHistoryChart(for: noted) == false)
    }

    @Test("A started window whose reset time is unknown keeps its chart area, which then shows the building caption")
    func startedWithoutResetKeepsTheChart() {
        let usedUnknownReset = DetailTestSupport.window(used: 0.5, resetsAt: nil)
        #expect(AgentDetailPresentation.hasNotStarted(usedUnknownReset) == false)
        #expect(AgentDetailPresentation.showsHistoryChart(for: usedUnknownReset))
    }

    @Test("A window that has reset since its reading has no current reading, so it has neither a chart nor a forecast")
    func justResetHasNoChartUntilANewReading() {
        let justReset = QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0,
                                    note: QuotaWindow.resetSinceReadingNote, reading: .outdated)
        #expect(AgentDetailPresentation.hasNotStarted(justReset) == false)
        #expect(AgentDetailPresentation.showsForecast(for: justReset) == false)
        #expect(AgentDetailPresentation.showsHistoryChart(for: justReset) == false)
    }

    @Test("A window whose usage was never entered, or whose period ended, has no forecast and no chart")
    func unreadWindowsHaveNoForecastOrChart() {
        let missing = QuotaWindow(id: "manual:weekly", kind: .weekly, title: "Weekly", usedFraction: 0,
                                  resetsAt: now.addingTimeInterval(7_200), note: WindowNotes.notEntered, reading: .missing)
        #expect(AgentDetailPresentation.showsForecast(for: missing) == false)
        #expect(AgentDetailPresentation.showsHistoryChart(for: missing) == false)
        #expect(AgentDetailPresentation.hasNotStarted(missing) == false)
    }

    @Test("A disabled window has no chart, whatever its reset time")
    func disabledHasNoChart() {
        let disabled = DetailTestSupport.window(used: 0, resetsAt: now.addingTimeInterval(7_200), disabled: true)
        #expect(AgentDetailPresentation.showsHistoryChart(for: disabled) == false)
    }

    @Test("A lone window spans the column, and two or more keep the adaptive grid")
    func loneWindowSpansTheColumn() {
        #expect(AgentDetailPresentation.panelsSpanFullWidth(windowCount: 1))
        #expect(AgentDetailPresentation.panelsSpanFullWidth(windowCount: 2) == false)
        #expect(AgentDetailPresentation.panelsSpanFullWidth(windowCount: 5) == false)
    }

    @Test("An ok reading with no windows says so only when it reports no facts; a failed refresh never says so")
    func noWindowsNoteNeedsAnOkReadingWithoutFacts() {
        let fact = UsageFact(label: "Last 5 hours", value: "1.25M tokens · $0.42")
        #expect(AgentDetailPresentation.showsNoWindowsNote(status: .ok, facts: []))
        #expect(AgentDetailPresentation.showsNoWindowsNote(status: .ok, facts: [fact]) == false)
        #expect(AgentDetailPresentation.showsNoWindowsNote(status: .failed("Not reachable."), facts: []) == false)
    }
}
