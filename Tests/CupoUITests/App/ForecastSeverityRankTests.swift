import Testing
import CupoCore
@testable import CupoUI

@Suite("How severe a forecast’s outlook is")
struct ForecastSeverityRankTests {
    @Test("The outlooks rise from calm to exhausted, and an idle or unknown window is calmest of all")
    func ranksRiseWithSeverity() {
        #expect(ForecastPresentation.severityRank(.notEnoughData) == 0)
        #expect(ForecastPresentation.severityRank(.idle) == 0)
        #expect(ForecastPresentation.severityRank(.onTrack) == 1)
        #expect(ForecastPresentation.severityRank(.tight) == 2)
        #expect(ForecastPresentation.severityRank(.willRunOut) == 3)
        #expect(ForecastPresentation.severityRank(.exhausted) == 4)
    }
}
