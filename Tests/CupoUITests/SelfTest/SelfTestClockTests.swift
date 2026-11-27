#if DEBUG
import Foundation
import Testing
@testable import CupoUI

@Suite("Self-test clock markers")
struct SelfTestClockTests {
    private let markers = ["AM", "PM"]

    @Test("A 12-hour time carries the marker as a word of its own")
    func markerPresent() {
        #expect(SelfTestClock.hasMarker("Today 5:49 PM", markers: markers))
        #expect(SelfTestClock.hasMarker("Sunday 4:59 am", markers: markers))
    }

    @Test("A 24-hour time carries no marker")
    func markerAbsent() {
        #expect(SelfTestClock.hasMarker("Today 17:49", markers: markers) == false)
        #expect(SelfTestClock.hasMarker("Tomorrow 09:00", markers: markers) == false)
    }

    @Test("A letter-run that merely contains the marker's letters does not count")
    func wholeWordsOnly() {
        #expect(SelfTestClock.hasMarker("Campaign 17:49", markers: markers) == false)
        #expect(SelfTestClock.hasMarker("Pmx 17:49", markers: markers) == false)
    }

    @Test("The markers of a locale are its AM and PM symbols, and none are blank")
    func localeMarkers() {
        let english = SelfTestClock.markers(for: Locale(identifier: "en_US"))
        #expect(english == ["AM", "PM"])
        #expect(SelfTestClock.markers(for: Locale(identifier: "ja_JP")).allSatisfy { !$0.isEmpty })
    }

    @Test("The markers of a locale recognise a time that the locale writes")
    func localeRecognisesOwnClock() {
        let markers = SelfTestClock.markers(for: Locale(identifier: "en_US"))
        #expect(SelfTestClock.hasMarker("Today 5:49 PM", markers: markers))
    }
}
#endif
