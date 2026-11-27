import Foundation
import Testing
@testable import CupoCore

@Suite struct AgeFormatterTests {
    private let now = PinnedFormatting.date(2026, 10, 11, 15, 0)

    @Test func underAMinuteIsJustNowIncludingFutureDates() {
        #expect(AgeFormatter.string(since: now, now: now) == "just now")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(-59), now: now) == "just now")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(30), now: now) == "just now")
    }

    @Test func minutesHoursAndDaysFollowTheirBoundaries() {
        #expect(AgeFormatter.string(since: now.addingTimeInterval(-60), now: now) == "1m ago")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(-120), now: now) == "2m ago")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(-3599), now: now) == "59m ago")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(-3600), now: now) == "1h ago")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(-3 * 3600), now: now) == "3h ago")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(-86_399), now: now) == "23h ago")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(-86_400), now: now) == "1d ago")
        #expect(AgeFormatter.string(since: now.addingTimeInterval(-2 * 86_400), now: now) == "2d ago")
    }
}
