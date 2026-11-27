import Foundation
import Testing
@testable import CupoCore

@Suite struct FlexibleDateParserTests {
    /// Asserts that `text` parses to the Unix time `expected`, to within a millisecond.
    private func expectInstant(_ text: String, _ expected: Double, sourceLocation: SourceLocation = #_sourceLocation) {
        guard let date = FlexibleDateParser.parse(text) else {
            Issue.record("\(text) did not parse", sourceLocation: sourceLocation)
            return
        }
        #expect(abs(date.timeIntervalSince1970 - expected) < 0.001, sourceLocation: sourceLocation)
    }

    @Test func parsesEveryIsoFormatInTheSpecification() {
        expectInstant("2026-10-11T20:49:59.918614+00:00", 1_791_751_799.918614)
        expectInstant("2026-10-18T07:59:00+00:00", 1_792_310_340)
        expectInstant("2026-10-16T12:09:31Z", 1_792_152_571)
        expectInstant("2026-10-09T17:00:35.500543Z", 1_791_565_235.500543)
        expectInstant("2026-10-11T13:37:56.266003-03:00", 1_791_736_676.266003)
    }

    @Test func parsesUnixSecondsAndMillisecondsFromNumbers() {
        let seconds = FlexibleDateParser.date(from: .number(1_791_751_107))
        #expect(abs((seconds?.timeIntervalSince1970 ?? 0) - 1_791_751_107) < 0.001)
        let milliseconds = FlexibleDateParser.date(from: .number(1_792_025_372_304))
        #expect(abs((milliseconds?.timeIntervalSince1970 ?? 0) - 1_792_025_372.304) < 0.001)
    }

    @Test func dateFromAStringUsesTheIsoParser() {
        let date = FlexibleDateParser.date(from: .string("2026-10-16T12:09:31Z"))
        #expect(abs((date?.timeIntervalSince1970 ?? 0) - 1_792_152_571) < 0.001)
    }

    @Test func numberBoundaryDecidesSecondsOrMilliseconds() {
        // Just below 100 000 000 000 the number is read as seconds.
        let justBelow = FlexibleDateParser.date(from: .number(99_999_999_999))
        #expect(abs((justBelow?.timeIntervalSince1970 ?? 0) - 99_999_999_999) < 0.001)
        // At the boundary it is read as milliseconds: 100 000 000 000 ms is 100 000 000 s.
        let atBoundary = FlexibleDateParser.date(from: .number(100_000_000_000))
        #expect(abs((atBoundary?.timeIntervalSince1970 ?? 0) - 100_000_000) < 0.001)
    }

    @Test func nonTimeValuesGiveNil() {
        #expect(FlexibleDateParser.date(from: .null) == nil)
        #expect(FlexibleDateParser.date(from: .bool(true)) == nil)
        #expect(FlexibleDateParser.date(from: .array([.number(1)])) == nil)
        #expect(FlexibleDateParser.date(from: .object([:])) == nil)
        #expect(FlexibleDateParser.date(from: .number(.nan)) == nil)
        #expect(FlexibleDateParser.date(from: .number(.infinity)) == nil)
    }

    @Test(arguments: ["5", "52", "521", "5210", "52100", "521000", "5210000", "52100000", "521000000"])
    func fractionalSecondsWithOneToNineDigitsParse(digits: String) {
        let fraction = Double("0.\(digits)") ?? .nan
        expectInstant("2026-10-16T12:09:31.\(digits)Z", 1_792_152_571 + fraction)
    }

    @Test func numericOffsetsInEveryNotation() {
        expectInstant("2026-10-16T15:39:31+03:30", 1_792_152_571)
        expectInstant("2026-10-16T09:09:31-03:00", 1_792_152_571)
        expectInstant("2026-10-16T12:09:31+0000", 1_792_152_571)
        expectInstant("2026-10-16T09:09:31-0300", 1_792_152_571)
        expectInstant("2026-10-16T12:09:31+00", 1_792_152_571)
    }

    @Test func lowercaseSeparatorAndZoneAreAccepted() {
        expectInstant("2026-10-16t12:09:31z", 1_792_152_571)
    }

    @Test func datesBeforeTheUnixEpochAreExact() {
        expectInstant("1969-12-31T23:59:59Z", -1)
        expectInstant("1900-01-01T00:00:00Z", -2_208_988_800)
    }

    @Test func leapDayIsValidOnlyInLeapYears() {
        expectInstant("2024-02-29T00:00:00Z", 1_709_164_800)
        #expect(FlexibleDateParser.parse("2000-02-29T00:00:00Z") != nil)
        #expect(FlexibleDateParser.parse("2025-02-29T00:00:00Z") == nil)
        #expect(FlexibleDateParser.parse("1900-02-29T00:00:00Z") == nil)
    }

    @Test(arguments: [
        "", "garbage", "2026-10-16", "2026-10-16T12:09:31", "2026-13-01T00:00:00Z",
        "2026-02-30T00:00:00Z", "2026-10-16T24:00:00Z", "2026-10-16T12:60:00Z",
        "2026-10-16T12:09:60Z", "2026-10-16T12:09:31.Z", "2026-10-16T12:09:31.1234567890Z",
        "2026-10-16T12:09:31+25:00", "2026-10-16T12:09:31+05:7", "2026-10-16T12:09:31Zjunk",
        "16/10/2026 12:09:31Z",
    ])
    func garbageReturnsNil(text: String) {
        #expect(FlexibleDateParser.parse(text) == nil)
    }
}
