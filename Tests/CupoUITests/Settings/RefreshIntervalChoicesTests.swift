import Testing
import CupoCore
@testable import CupoUI

@Suite("Refresh interval choices")
struct RefreshIntervalChoicesTests {
    @Test("Each offered interval is labelled in minutes, with the singular for one minute")
    func labels() {
        #expect(RefreshIntervalChoices.label(seconds: 60) == "1 minute")
        #expect(RefreshIntervalChoices.label(seconds: 120) == "2 minutes")
        #expect(RefreshIntervalChoices.label(seconds: 300) == "5 minutes")
        #expect(RefreshIntervalChoices.label(seconds: 1800) == "30 minutes")
    }

    @Test("Every offered interval is the nearest choice to itself")
    func offeredValuesAreKept() {
        for seconds in AppSettings.allowedRefreshIntervals {
            #expect(RefreshIntervalChoices.nearest(to: seconds) == seconds)
        }
    }

    @Test("A stored value between two choices shows the nearer one, and a tie shows the smaller")
    func nearest() {
        #expect(RefreshIntervalChoices.nearest(to: 45) == 60)
        #expect(RefreshIntervalChoices.nearest(to: 1000) == 900)
        #expect(RefreshIntervalChoices.nearest(to: 5000) == 1800)
        #expect(RefreshIntervalChoices.nearest(to: 90) == 60)
    }
}
