import Foundation
import Testing
@testable import CupoUI

@Suite("Connection check time")
struct ConnectionCheckLabelTests {
    /// 17:45 in UTC, so the expected clock times do not depend on the machine’s zone.
    private let checkedAt = Date(timeIntervalSince1970: 1_791_740_700)

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    @Test("A 24-hour locale writes the time of the check as 17:45")
    func twentyFourHourClock() {
        let text = ConnectionCheckLabel.make(checkedAt: checkedAt, locale: Locale(identifier: "en_GB"), calendar: utc)
        #expect(text == "Checked at 17:45")
    }

    @Test("A 12-hour locale writes the same instant with AM or PM")
    func twelveHourClock() {
        let text = ConnectionCheckLabel.make(checkedAt: checkedAt, locale: Locale(identifier: "en_US"), calendar: utc)
        #expect(text.hasPrefix("Checked at 5:45"))
        #expect(text.hasSuffix("PM"))
    }
}
