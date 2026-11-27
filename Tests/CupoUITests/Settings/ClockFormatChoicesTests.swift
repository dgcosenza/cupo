import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Time format choices")
struct ClockFormatChoicesTests {
    private let english = Locale(identifier: "en_US")

    /// The system sets the day period after a narrow no-break space (U+202F). The examples keep that typography; the tests
    /// read it as an ordinary space so that they state the wording, not the spacing.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test("The picker labels show the sample clock in 12-hour and 24-hour form")
    func labels() {
        let system = ClockFormatChoices.title(for: .system, base: english)
        let twelve = plain(ClockFormatChoices.title(for: .twelveHour, base: english))
        let twentyFour = ClockFormatChoices.title(for: .twentyFourHour, base: english)
        #expect(system == "System default")
        #expect(twelve == "12-hour (5:49 PM)")
        #expect(twentyFour == "24-hour (17:49)")
    }

    @Test("A 12-hour label in another language still shows the 12-hour clock")
    func twelveHourInSpanish() {
        let title = ClockFormatChoices.title(for: .twelveHour, base: Locale(identifier: "es_AR"))
        #expect(title.contains("5:49"))
        #expect(!title.contains("17:49"))
    }

    @Test("The live example reads Resets Today 17:49 in the 24-hour display locale")
    func captionTwentyFourHour() {
        let locale = ClockFormat.twentyFourHour.locale(from: english)
        let caption = ClockFormatChoices.caption(locale: locale)
        #expect(caption == "Resets Today 17:49")
    }

    @Test("The live example reads Resets Today 5:49 PM in the 12-hour display locale")
    func captionTwelveHour() {
        let locale = ClockFormat.twelveHour.locale(from: english)
        let caption = plain(ClockFormatChoices.caption(locale: locale))
        #expect(caption == "Resets Today 5:49 PM")
    }

    @Test("The sample reset is 17:49 on the day of the sample now, which is 09:00 the same day")
    func sampleTimes() {
        let calendar = ClockSample.calendar
        let reset = ClockSample.reset(in: calendar)
        let now = ClockSample.now(in: calendar)
        #expect(calendar.component(.hour, from: reset) == 17)
        #expect(calendar.component(.minute, from: reset) == 49)
        #expect(calendar.component(.hour, from: now) == 9)
        #expect(calendar.isDate(reset, inSameDayAs: now))
    }
}
