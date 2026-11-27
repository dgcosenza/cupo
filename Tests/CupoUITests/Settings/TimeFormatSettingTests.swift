import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoUI

/// The "Time format" setting followed from the model to every text that shows a reset time. A gauge, a row and the menu
/// bar popover’s rows draw a window through `WindowPresentation`; the detail panel writes its reset through
/// `AgentDetailPresentation`; a threshold notification uses `NotificationText`. Each reads the model’s `displayLocale`,
/// which the setting feeds. The instant and the calendar are the current ones, so the expected clock times hold anywhere.
@MainActor
@Suite("Time format setting, end to end")
struct TimeFormatSettingTests {
    private let calendar = Calendar.current

    /// 13:44 on 11 October 2026 in the current calendar; the reset tests place a reset at 17:49 that day.
    private func now() throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 11, hour: 13, minute: 44)))
    }

    /// A model whose clock setting is `format`, over in-memory storage.
    private func makeModel(_ format: ClockFormat) -> AppModel {
        let model = AppModel(
            registry: ProviderRegistry([]),
            storage: InMemoryAppStorage(),
            environment: TestEnvironment.make().environment
        )
        model.settings.clockFormat = format
        return model
    }

    /// A 5-hour window with a reset at `resetsAt`.
    private func window(resetsAt: Date) -> QuotaWindow {
        QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.22,
                    resetsAt: resetsAt, duration: 18_000)
    }

    /// The text a gauge or a row shows for the window, written with the model’s display locale.
    private func gaugeText(_ model: AppModel, resetsAt: Date, now: Date) -> String? {
        WindowPresentation(window: window(resetsAt: resetsAt), mode: model.settings.displayMode,
                           locale: model.settings.displayLocale, now: now).absoluteTime
    }

    /// The system sets the day period after a narrow no-break space (U+202F). The tests state the wording, not the spacing.
    private func plain(_ text: String?) -> String? {
        text?.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test("A 24-hour setting writes the reset as 17:49 in a gauge, a row and the popover")
    func twentyFourHourInWindowRows() throws {
        let now = try now()
        let model = makeModel(.twentyFourHour)
        #expect(gaugeText(model, resetsAt: now.addingTimeInterval(14_700), now: now) == "Today 17:49")
    }

    @Test("A 24-hour setting writes the reset as 17:49 in the detail panel")
    func twentyFourHourInTheDetail() throws {
        let now = try now()
        let model = makeModel(.twentyFourHour)
        let reset = now.addingTimeInterval(14_700)
        #expect(AgentDetailPresentation.resetTime(reset, now: now, locale: model.settings.displayLocale,
                                                  calendar: calendar) == "Today 17:49")
    }

    @Test("A 24-hour setting writes the reset as 17:49 in a threshold notification")
    func twentyFourHourInNotifications() throws {
        let now = try now()
        let model = makeModel(.twentyFourHour)
        let event = UsageNotificationEvent(
            kind: .thresholdCrossed(percentUsed: 80), accountID: UUID(), accountName: "Claude Code",
            windowID: "five_hour", windowTitle: "5-hour window", usedFraction: 0.8,
            resetsAt: now.addingTimeInterval(14_700), id: "threshold|clock"
        )
        let content = NotificationText.make(for: event, mode: model.settings.displayMode, now: now,
                                            locale: model.settings.displayLocale, calendar: calendar)
        #expect(content.body == "20% left. Resets in 4h 05m (Today 17:49).")
    }

    @Test("A 12-hour setting writes the reset with its day period, in a gauge, the detail and a notification")
    func twelveHourEverywhere() throws {
        let now = try now()
        let model = makeModel(.twelveHour)
        let reset = now.addingTimeInterval(14_700)
        #expect(Locale.Components(locale: model.settings.displayLocale).hourCycle == .oneToTwelve)

        let gauge = try #require(plain(gaugeText(model, resetsAt: reset, now: now)))
        #expect(gauge.hasPrefix("Today 5:49"))
        #expect(!gauge.contains("17:49"))

        let detail = plain(AgentDetailPresentation.resetTime(reset, now: now, locale: model.settings.displayLocale,
                                                             calendar: calendar))
        #expect(detail == gauge)

        let event = UsageNotificationEvent(
            kind: .thresholdCrossed(percentUsed: 80), accountID: UUID(), accountName: "Claude Code",
            windowID: "five_hour", windowTitle: "5-hour window", usedFraction: 0.8, resetsAt: reset, id: "threshold|clock"
        )
        let body = plain(NotificationText.make(for: event, mode: .remaining, now: now,
                                               locale: model.settings.displayLocale, calendar: calendar).body)
        #expect(body == "20% left. Resets in 4h 05m (\(gauge)).")
    }

    @Test("The English 12-hour clock marks the reset as PM")
    func englishTwelveHourHasItsDayPeriod() throws {
        let now = try now()
        let english = ClockFormat.twelveHour.locale(from: Locale(identifier: "en_US"))
        let text = plain(WindowPresentation(window: window(resetsAt: now.addingTimeInterval(14_700)), mode: .remaining,
                                            locale: english, now: now).absoluteTime)
        #expect(text == "Today 5:49 PM")
    }

    @Test("Changing the setting on the model changes the text the same reset produces")
    func changingTheSettingChangesTheText() throws {
        let now = try now()
        let reset = now.addingTimeInterval(14_700)
        let model = makeModel(.twentyFourHour)
        let before = gaugeText(model, resetsAt: reset, now: now)
        model.settings.clockFormat = .twelveHour
        let after = gaugeText(model, resetsAt: reset, now: now)
        #expect(before == "Today 17:49")
        #expect(after != before)
        #expect(plain(after)?.contains("5:49") == true)
    }

    @Test("The system setting follows the Mac’s own clock, which is the locale’s own hour cycle")
    func systemSettingUsesTheSystemLocale() {
        let model = makeModel(.system)
        #expect(model.settings.displayLocale == ClockFormat.system.locale(from: .current))
    }
}
