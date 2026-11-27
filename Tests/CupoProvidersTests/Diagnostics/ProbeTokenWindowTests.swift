import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The intervals of the token probe: where each one starts and ends, and how the report names them.
@Suite struct ProbeTokenWindowTests {
    private let now = ProbeTokenTestSupport.now

    @Test func theIntervalsEndNowAndReachFiveHours24HoursAndSevenDaysBack() {
        #expect(ProbeTokenWindow.intervals(endingAt: now) == [
            DateInterval(start: now.addingTimeInterval(-18_000), end: now),
            DateInterval(start: now.addingTimeInterval(-86_400), end: now),
            DateInterval(start: now.addingTimeInterval(-604_800), end: now),
        ])
    }

    @Test func theReportAndTheJSONNameEachIntervalInOrder() {
        #expect(ProbeTokenWindow.allCases.map(\.label) == ["Last 5 hours", "Last 24 hours", "Last 7 days"])
        #expect(ProbeTokenWindow.allCases.map(\.jsonName) == ["last5Hours", "last24Hours", "last7Days"])
    }
}
