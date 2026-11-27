import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The billing-document mapping on its own: the window, its period identity, its duration and its reset instant.
@Suite struct GrokBuildMapperTests {
    /// The window that the mapper produces for a `config` object written as JSON text.
    private func window(_ config: String) throws -> QuotaWindow {
        let root = try JSONValue.parse(#"{"config":\#(config)}"#)
        let reading = try GrokBuildUsageMapper.reading(from: root, planName: nil, accountLabel: nil)
        return try #require(reading.windows.first)
    }

    /// The error the mapper throws for a billing document written as JSON text, or `nil` when it returns a reading.
    private func mapperError(_ document: String) throws -> ProviderError? {
        let root = try JSONValue.parse(document)
        do {
            _ = try GrokBuildUsageMapper.reading(from: root, planName: nil, accountLabel: nil)
            return nil
        } catch let error as ProviderError {
            return error
        }
    }

    // MARK: The fixtures

    @Test func fullFixtureBecomesOneWeeklyWindowThatIsUsedInFull() throws {
        let root = try JSONValue.parse(GrokBuildFixtures.billing)
        let reading = try GrokBuildUsageMapper.reading(from: root, planName: nil, accountLabel: nil)
        #expect(reading.windows.count == 1)
        let weekly = try #require(reading.windows.first)
        #expect(weekly.id == "weekly")
        #expect(weekly.kind == .weekly)
        #expect(weekly.title == "Weekly")
        #expect(weekly.group == nil)
        #expect(weekly.usedFraction == 1)
        #expect(GrokBuildRig.sameInstant(weekly.resetsAt, GrokBuildFixtures.periodEnd))
        #expect(weekly.duration == 604_800)
        #expect(weekly.isDisabled == false)
        #expect(weekly.note == nil)
    }

    @Test func partialFixtureBecomesAFortySevenPercentWeeklyWindow() throws {
        let root = try JSONValue.parse(GrokBuildFixtures.billingPartial)
        let reading = try GrokBuildUsageMapper.reading(from: root, planName: nil, accountLabel: nil)
        #expect(reading.windows.count == 1)
        let weekly = try #require(reading.windows.first)
        #expect(weekly.id == "weekly")
        #expect(weekly.kind == .weekly)
        #expect(weekly.title == "Weekly")
        #expect(weekly.usedFraction == 0.47)
        #expect(GrokBuildRig.sameInstant(weekly.resetsAt, GrokBuildFixtures.periodEnd))
        #expect(weekly.duration == 604_800)
    }

    @Test func thePlanAndLabelArePassedThroughAndTheSourceIsLive() throws {
        let root = try JSONValue.parse(GrokBuildFixtures.billingPartial)
        let reading = try GrokBuildUsageMapper.reading(from: root, planName: "SuperGrok", accountLabel: "person@example.com")
        #expect(reading.planName == "SuperGrok")
        #expect(reading.accountLabel == "person@example.com")
        #expect(reading.source == .liveAPI)
        #expect(reading.dataAsOf == nil)
    }

    // MARK: Credit usage

    @Test func aValueAboveTheWholeIsClampedToFullUse() throws {
        let w = try window(#"{"creditUsagePercent":250}"#)
        #expect(w.usedFraction == 1)
    }

    @Test func aNegativeValueIsClampedToNoUse() throws {
        let w = try window(#"{"creditUsagePercent":-10}"#)
        #expect(w.usedFraction == 0)
    }

    @Test func aNumericStringIsReadAsThePercentage() throws {
        let w = try window(#"{"creditUsagePercent":"47"}"#)
        #expect(w.usedFraction == 0.47)
    }

    @Test func anAbsentCreditFigureIsUnavailable() throws {
        let error = try mapperError(#"{"config":{}}"#)
        #expect(error == .unavailable("Grok reported no credit usage for this account."))
    }

    @Test func aDocumentWithNoConfigIsUnavailable() throws {
        let error = try mapperError("{}")
        #expect(error == .unavailable("Grok reported no credit usage for this account."))
    }

    @Test func aNullCreditFigureIsUnavailable() throws {
        let error = try mapperError(#"{"config":{"creditUsagePercent":null}}"#)
        #expect(error == .unavailable("Grok reported no credit usage for this account."))
    }

    @Test func aCreditFigureThatIsNotANumberIsUnreadable() throws {
        let error = try mapperError(#"{"config":{"creditUsagePercent":"lots"}}"#)
        #expect(error == .invalidResponse("Grok Build sent a response Cupo could not read."))
    }

    @Test func aBooleanCreditFigureIsNotReadAsANumber() throws {
        let error = try mapperError(#"{"config":{"creditUsagePercent":true}}"#)
        #expect(error == .invalidResponse("Grok Build sent a response Cupo could not read."))
    }

    @Test func aDocumentThatIsNotAnObjectIsUnreadable() throws {
        for document in ["[]", #""text""#, "null", "42"] {
            let error = try mapperError(document)
            #expect(error == .invalidResponse("Grok Build sent a response Cupo could not read."))
        }
    }

    @Test func aZeroCreditFigureIsAnUnusedWindowNotAnAbsentOne() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-10-06T21:42:39.813999+00:00","end":"2026-10-13T21:42:39.813999+00:00"},"creditUsagePercent":0}"#)
        #expect(w.id == "weekly")
        #expect(w.usedFraction == 0)
        #expect(GrokBuildRig.sameInstant(w.resetsAt, GrokBuildFixtures.periodEnd))
    }

    @Test func aFigureOutsideTheRangeOfADoubleIsClampedOrUnreadable() throws {
        // 1e308 is a finite figure far above the whole, so it is full use. 1e400 overflows to infinity, which is no figure.
        let high = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY"},"creditUsagePercent":1e308}"#)
        let low = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY"},"creditUsagePercent":-1e308}"#)
        #expect(high.usedFraction == 1)
        #expect(low.usedFraction == 0)
        let error = try mapperError(#"{"config":{"creditUsagePercent":1e400}}"#)
        #expect(error == .invalidResponse("Grok Build sent a response Cupo could not read."))
    }

    // MARK: Period identity

    @Test func aWeeklyTypeIsTheStandardWeeklyWindowWithItsMeasuredLength() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-10-08T00:00:00Z","end":"2026-10-11T00:00:00Z"},"creditUsagePercent":10}"#)
        #expect(w.id == "weekly")
        #expect(w.kind == .weekly)
        #expect(w.title == "Weekly")
        // Three days, not the nominal week: the measured length is the duration.
        #expect(w.duration == 259_200)
    }

    @Test func aMonthlyTypeIsTheStandardMonthlyWindowWithItsMeasuredLength() throws {
        // October has 31 days, so the measured length differs from the nominal 30 days.
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_MONTHLY","start":"2026-10-01T00:00:00Z","end":"2026-11-01T00:00:00Z"},"creditUsagePercent":10}"#)
        #expect(w.id == "monthly")
        #expect(w.kind == .monthly)
        #expect(w.title == "Monthly")
        #expect(w.duration == 2_678_400)
    }

    @Test func aDailyTypeIsTheStandardDailyWindow() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_DAILY","start":"2026-10-11T00:00:00Z","end":"2026-10-12T00:00:00Z"},"creditUsagePercent":10}"#)
        #expect(w.id == "daily")
        #expect(w.kind == .daily)
        #expect(w.title == "Daily")
        #expect(w.duration == 86_400)
    }

    @Test func aTypeIsMatchedWhateverItsCase() throws {
        let w = try window(#"{"currentPeriod":{"type":"usage_period_type_weekly"},"creditUsagePercent":10}"#)
        #expect(w.kind == .weekly)
    }

    @Test func aWeeklyTypeWithoutDatesKeepsTheNominalWeek() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY"},"creditUsagePercent":10}"#)
        #expect(w.kind == .weekly)
        #expect(w.duration == 604_800)
        #expect(w.resetsAt == nil)
    }

    @Test func aDeclaredTypeWinsOverTheMeasuredLength() throws {
        // Three days is not a week, but the declared type decides.
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-10-08T00:00:00Z","end":"2026-10-11T00:00:00Z"},"creditUsagePercent":10}"#)
        #expect(w.kind == .weekly)
    }

    @Test func anUnknownTypeIsClassifiedByItsLengthAsAWeek() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_UNSPECIFIED","start":"2026-10-04T00:00:00Z","end":"2026-10-11T00:00:00Z"},"creditUsagePercent":10}"#)
        #expect(w.id == "weekly")
        #expect(w.kind == .weekly)
        #expect(w.duration == 604_800)
    }

    @Test func anUnknownTypeIsClassifiedByItsLengthAsAMonth() throws {
        let w = try window(#"{"currentPeriod":{"start":"2026-10-01T00:00:00Z","end":"2026-10-31T00:00:00Z"},"creditUsagePercent":10}"#)
        #expect(w.id == "monthly")
        #expect(w.kind == .monthly)
        #expect(w.duration == 2_592_000)
    }

    @Test func aPeriodOfNoRecognisedTypeAndLengthIsACustomBillingPeriod() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_SPECIAL","start":"2026-10-10T00:00:00Z","end":"2026-10-12T00:00:00Z"},"creditUsagePercent":10}"#)
        #expect(w.id == "period")
        #expect(w.kind == .custom)
        #expect(w.title == "Billing period")
        #expect(w.duration == 172_800)
    }

    @Test func aCustomPeriodWithoutDatesHasNoDuration() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_SPECIAL"},"creditUsagePercent":10}"#)
        #expect(w.id == "period")
        #expect(w.kind == .custom)
        #expect(w.duration == nil)
        #expect(w.resetsAt == nil)
    }

    @Test func anAbsentCurrentPeriodUsesTheFlatFieldsAndClassifiesByTheirLength() throws {
        let w = try window(#"{"billingPeriodStart":"2026-10-06T21:42:39.813999+00:00","billingPeriodEnd":"2026-10-13T21:42:39.813999+00:00","creditUsagePercent":47}"#)
        #expect(w.id == "weekly")
        #expect(w.kind == .weekly)
        #expect(w.title == "Weekly")
        #expect(w.usedFraction == 0.47)
        #expect(GrokBuildRig.sameInstant(w.resetsAt, GrokBuildFixtures.periodEnd))
        #expect(w.duration == 604_800)
    }

    @Test func aCurrentPeriodOfTheWrongShapeIsTreatedAsAbsent() throws {
        for period in [#""USAGE_PERIOD_TYPE_WEEKLY""#, "[]", "null", "42"] {
            let w = try window(#"{"currentPeriod":\#(period),"billingPeriodStart":"2026-10-06T21:42:39.813999+00:00","billingPeriodEnd":"2026-10-13T21:42:39.813999+00:00","creditUsagePercent":47}"#)
            #expect(w.id == "weekly", "currentPeriod: \(period)")
            #expect(w.duration == 604_800, "currentPeriod: \(period)")
            #expect(GrokBuildRig.sameInstant(w.resetsAt, GrokBuildFixtures.periodEnd), "currentPeriod: \(period)")
        }
    }

    @Test func theLengthBoundariesOfTheWeekAndTheMonthAreInclusive() throws {
        let sixDays = try window(Self.untypedPeriod(seconds: 6 * 86_400))
        let eightDays = try window(Self.untypedPeriod(seconds: 8 * 86_400))
        let eightDaysAndASecond = try window(Self.untypedPeriod(seconds: 8 * 86_400 + 1))
        let justUnderSixDays = try window(Self.untypedPeriod(seconds: 6 * 86_400 - 1))
        let twentySevenDays = try window(Self.untypedPeriod(seconds: 27 * 86_400))
        let thirtyTwoDays = try window(Self.untypedPeriod(seconds: 32 * 86_400))
        let thirtyTwoDaysAndASecond = try window(Self.untypedPeriod(seconds: 32 * 86_400 + 1))
        let justUnderTwentySevenDays = try window(Self.untypedPeriod(seconds: 27 * 86_400 - 1))
        #expect(sixDays.kind == .weekly)
        #expect(eightDays.kind == .weekly)
        #expect(eightDaysAndASecond.kind == .custom)
        #expect(justUnderSixDays.kind == .custom)
        #expect(twentySevenDays.kind == .monthly)
        #expect(thirtyTwoDays.kind == .monthly)
        #expect(thirtyTwoDaysAndASecond.kind == .custom)
        #expect(justUnderTwentySevenDays.kind == .custom)
    }

    /// A `config` whose untyped period starts at 2026-10-01T00:00:00Z and lasts `seconds`.
    private static func untypedPeriod(seconds: Int) -> String {
        let start = Date(timeIntervalSince1970: 1_790_812_800)
        let end = start.addingTimeInterval(TimeInterval(seconds))
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .gmt
        return #"{"currentPeriod":{"start":"\#(formatter.string(from: start))","end":"\#(formatter.string(from: end))"},"creditUsagePercent":10}"#
    }

    // MARK: Reset instant and fallbacks

    @Test func theResetIsTheEndOfThePeriodAndTheStartIsTheMeasuredStart() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-10-06T21:42:39.813999+00:00","end":"2026-10-13T21:42:39.813999+00:00"},"creditUsagePercent":10}"#)
        #expect(GrokBuildRig.sameInstant(w.resetsAt, GrokBuildFixtures.periodEnd))
        #expect(GrokBuildRig.sameInstant(w.startsAt, GrokBuildFixtures.periodStart))
    }

    @Test func theFlatBillingFieldsStandInForMissingPeriodDates() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY"},"billingPeriodStart":"2026-10-06T21:42:39.813999+00:00","billingPeriodEnd":"2026-10-13T21:42:39.813999+00:00","creditUsagePercent":10}"#)
        #expect(GrokBuildRig.sameInstant(w.resetsAt, GrokBuildFixtures.periodEnd))
        #expect(w.duration == 604_800)
    }

    @Test func aPeriodDateThatCannotBeReadFallsBackToTheFlatField() throws {
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"not a date"},"billingPeriodEnd":"2026-10-13T21:42:39.813999+00:00","creditUsagePercent":10}"#)
        #expect(GrokBuildRig.sameInstant(w.resetsAt, GrokBuildFixtures.periodEnd))
    }

    @Test func unixSecondsAndMillisecondsAreReadAsTheResetInstant() throws {
        let seconds = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":1791927759},"creditUsagePercent":10}"#)
        let millis = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":1791927759000},"creditUsagePercent":10}"#)
        #expect(GrokBuildRig.sameInstant(seconds.resetsAt, Date(timeIntervalSince1970: 1_791_927_759)))
        #expect(GrokBuildRig.sameInstant(millis.resetsAt, Date(timeIntervalSince1970: 1_791_927_759)))
    }

    @Test func aResetInThePastIsKeptForTheUserInterfaceToProject() throws {
        // 2026-10-01T00:00:00Z lies ten days before the reference instant.
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-10-01T00:00:00Z"},"creditUsagePercent":10}"#)
        let reset = try #require(w.resetsAt)
        #expect(GrokBuildRig.sameInstant(reset, Date(timeIntervalSince1970: 1_790_812_800)))
        #expect(reset < TestEnvironment.referenceNow)
    }

    @Test func aMeasuredLengthThatIsNotPositiveFallsBackToTheNominalLength() throws {
        // The end precedes the start, so the length is not a duration and the standard week applies.
        let w = try window(#"{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-10-13T00:00:00Z","end":"2026-10-06T00:00:00Z"},"creditUsagePercent":10}"#)
        #expect(w.duration == 604_800)
    }
}
