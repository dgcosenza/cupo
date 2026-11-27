import Foundation
import Testing
@testable import CupoCore
@testable import CupoProviders

/// The "not started" and disabled rules, the fraction rules and the bucket-skipping rules of the mapper.
@Suite struct AntigravityUsageMapperWindowTests {
    private let now = AntigravityFixtures.fixtureNow
    private let notStarted = "Starts with your next request"
    private let disabled = "Not applicable right now"

    /// The reading of a one-group document holding `buckets`, read at `moment` (the fixture clock by default).
    private func mapped(_ buckets: [JSONValue], at moment: Date? = nil) throws -> ProviderReading {
        try AntigravityUsageMapper.reading(
            from: AntigravityDocument.document(groups: [AntigravityDocument.group(buckets: buckets)]),
            now: moment ?? now
        )
    }

    /// The first window of a one-group document holding `buckets`.
    private func singleWindow(_ buckets: [JSONValue], at moment: Date? = nil) throws -> QuotaWindow {
        let reading = try mapped(buckets, at: moment)
        return try #require(reading.windows.first)
    }

    /// A 5-hour bucket reported at `reportedAt`, whose reset is `reportedAt + 5 h + offset` seconds.
    private func fiveHourBucket(reportedAt: Date, offset: TimeInterval = 0, remaining: Double = 1) -> JSONValue {
        AntigravityDocument.bucket(
            window: "5h",
            remaining: .number(remaining),
            resetTime: AntigravityDocument.seconds(reportedAt.addingTimeInterval(18_000 + offset))
        )
    }

    // MARK: "Not started" tolerance (the reset is within 120 s of now + 5 h)

    @Test(arguments: [-120.0, -1.0, 0.0, 1.0, 120.0])
    func resetInsideTheToleranceMeansNotStarted(offset: Double) throws {
        let window = try singleWindow([fiveHourBucket(reportedAt: now, offset: offset)])
        #expect(window.resetsAt == nil)
        #expect(window.note == notStarted)
        #expect(window.usedFraction == 0)
    }

    @Test(arguments: [-121.0, 121.0, 600.0])
    func resetOutsideTheToleranceKeepsItsInstant(offset: Double) throws {
        let window = try singleWindow([fiveHourBucket(reportedAt: now, offset: offset)])
        #expect(window.resetsAt == now.addingTimeInterval(18_000 + offset))
        #expect(window.note == nil)
    }

    @Test func slidingResetOfALaterReadingIsStillNotStarted() throws {
        let later = now.addingTimeInterval(900)
        let window = try singleWindow([fiveHourBucket(reportedAt: later)], at: later)
        #expect(window.resetsAt == nil)
        #expect(window.note == notStarted)
    }

    @Test func nearlyFullRemainingCountsAsUnusedAtTheThreshold() throws {
        let window = try singleWindow([fiveHourBucket(reportedAt: now, remaining: 0.9999)])
        #expect(window.resetsAt == nil)
        #expect(window.note == notStarted)
    }

    @Test func remainingBelowTheThresholdKeepsTheResetAtTheSameInstant() throws {
        let window = try singleWindow([fiveHourBucket(reportedAt: now, remaining: 0.9998)])
        #expect(window.resetsAt == now.addingTimeInterval(18_000))
        #expect(window.note == nil)
        #expect(abs(window.usedFraction - 0.0002) < 1e-12)
    }

    @Test func partlyUsedFiveHourWindowKeepsItsReset() throws {
        let window = try singleWindow([fiveHourBucket(reportedAt: now, remaining: 0.5)])
        #expect(window.resetsAt == now.addingTimeInterval(18_000))
        #expect(window.note == nil)
        #expect(window.usedFraction == 0.5)
    }

    @Test func weeklyWindowWithAFiveHourShapedResetIsNotNotStarted() throws {
        let bucket = AntigravityDocument.bucket(
            window: "weekly",
            remaining: .number(1),
            resetTime: AntigravityDocument.seconds(now.addingTimeInterval(18_000))
        )
        let window = try singleWindow([bucket])
        #expect(window.resetsAt == now.addingTimeInterval(18_000))
        #expect(window.note == nil)
        #expect(window.duration == 604_800)
    }

    // MARK: "Not started" for the weekly window: the same rule, with a week as the length

    /// An unused weekly bucket reported at `reportedAt`, whose reset is `reportedAt + 7 d + offset` seconds.
    private func weeklyBucket(reportedAt: Date, offset: TimeInterval = 0, remaining: Double = 1) -> JSONValue {
        AntigravityDocument.bucket(
            window: "weekly",
            remaining: .number(remaining),
            resetTime: AntigravityDocument.seconds(reportedAt.addingTimeInterval(604_800 + offset))
        )
    }

    @Test(arguments: [-120.0, 0.0, 120.0])
    func unusedWeeklyResetInsideTheToleranceMeansNotStarted(offset: Double) throws {
        let window = try singleWindow([weeklyBucket(reportedAt: now, offset: offset)])
        #expect(window.resetsAt == nil)
        #expect(window.note == notStarted)
        #expect(window.usedFraction == 0)
        #expect(window.duration == 604_800)
    }

    @Test(arguments: [-121.0, 121.0])
    func unusedWeeklyResetOutsideTheToleranceKeepsItsInstant(offset: Double) throws {
        let window = try singleWindow([weeklyBucket(reportedAt: now, offset: offset)])
        #expect(window.resetsAt == now.addingTimeInterval(604_800 + offset))
        #expect(window.note == nil)
    }

    @Test func aPartlyUsedWeeklyWindowKeepsItsResetAWeekAway() throws {
        let window = try singleWindow([weeklyBucket(reportedAt: now, remaining: 0.5)])
        #expect(window.resetsAt == now.addingTimeInterval(604_800))
        #expect(window.note == nil)
        #expect(window.usedFraction == 0.5)
    }

    @Test func aDisabledUnusedWeeklyWindowSaysNotApplicableAndKeepsItsReset() throws {
        let bucket = AntigravityDocument.bucket(
            window: "weekly",
            remaining: .number(1),
            resetTime: AntigravityDocument.seconds(now.addingTimeInterval(604_800)),
            disabled: .bool(true)
        )
        let window = try singleWindow([bucket])
        #expect(window.isDisabled == true)
        #expect(window.note == disabled)
        #expect(window.resetsAt == now.addingTimeInterval(604_800))
    }

    @Test func unusedFiveHourBucketWithoutAResetTimeHasNoNote() throws {
        let window = try singleWindow([AntigravityDocument.bucket(window: "5h", remaining: .number(1))])
        #expect(window.resetsAt == nil)
        #expect(window.note == nil)
        #expect(window.isDisabled == false)
    }

    // MARK: Disabled buckets

    @Test func disabledBucketKeepsItsResetAndSaysNotApplicable() throws {
        let bucket = AntigravityDocument.bucket(
            window: "5h",
            remaining: .number(1),
            resetTime: AntigravityDocument.seconds(now.addingTimeInterval(18_000)),
            disabled: .bool(true)
        )
        let window = try singleWindow([bucket])
        #expect(window.isDisabled == true)
        #expect(window.note == disabled)
        #expect(window.resetsAt == now.addingTimeInterval(18_000))
        #expect(window.usedFraction == 0)
    }

    @Test func disabledFlagFalseLeavesTheWindowEnabled() throws {
        let window = try singleWindow([AntigravityDocument.bucket(disabled: .bool(false))])
        #expect(window.isDisabled == false)
        #expect(window.note == nil)
    }

    // MARK: Fractions

    @Test func zeroRemainingIsARealExhaustedWindow() throws {
        let bucket = AntigravityDocument.bucket(
            window: "weekly",
            remaining: .number(0),
            resetTime: AntigravityDocument.seconds(now.addingTimeInterval(3_600))
        )
        let window = try singleWindow([bucket])
        #expect(window.usedFraction == 1)
        #expect(window.resetsAt == now.addingTimeInterval(3_600))
        #expect(window.note == nil)
    }

    @Test func remainingFractionIsConvertedToUsed() throws {
        let window = try singleWindow([AntigravityDocument.bucket(remaining: .number(0.25))])
        #expect(window.usedFraction == 0.75)
    }

    @Test func numericTextRemainingIsReadAsANumber() throws {
        let window = try singleWindow([AntigravityDocument.bucket(remaining: .string("0.25"))])
        #expect(window.usedFraction == 0.75)
    }

    @Test func remainingOutsideZeroToOneIsClampedIntoRange() throws {
        let reading = try mapped([
            AntigravityDocument.bucket(id: "over", remaining: .number(-0.5)),
            AntigravityDocument.bucket(id: "under", remaining: .number(1.5)),
        ])
        #expect(reading.windows.map(\.usedFraction) == [1, 0])
    }

    // MARK: Buckets and groups that are skipped

    @Test func bucketWithoutRemainingFractionIsSkippedAndTheOthersKept() throws {
        let reading = try mapped([
            AntigravityDocument.bucket(id: "missing", remaining: nil),
            AntigravityDocument.bucket(id: "kept", remaining: .number(0.5)),
        ])
        #expect(reading.windows.map(\.id) == ["kept"])
    }

    @Test(arguments: [JSONValue.null, .bool(true), .string("n/a"), .array([]), .object([:])])
    func nonNumericRemainingIsSkipped(remaining: JSONValue) throws {
        let reading = try mapped([
            AntigravityDocument.bucket(id: "bad", remaining: remaining),
            AntigravityDocument.bucket(id: "good", remaining: .number(0.5)),
        ])
        #expect(reading.windows.map(\.id) == ["good"])
    }

    @Test func bucketThatIsNotAnObjectIsSkipped() throws {
        let reading = try mapped([.string("not a bucket"), AntigravityDocument.bucket(id: "good")])
        #expect(reading.windows.map(\.id) == ["good"])
    }

    @Test func groupThatIsNotAnObjectIsIgnored() throws {
        let document = AntigravityDocument.document(groups: [
            .string("not a group"),
            AntigravityDocument.group(name: "Models", buckets: [AntigravityDocument.bucket(id: "good")]),
        ])
        let reading = try AntigravityUsageMapper.reading(from: document, now: now)
        #expect(reading.windows.map(\.id) == ["good"])
    }

    @Test func groupWithoutBucketsContributesNoWindow() throws {
        let document = AntigravityDocument.document(groups: [
            AntigravityDocument.group(name: "Empty", buckets: []),
            AntigravityDocument.group(name: "Models", buckets: [AntigravityDocument.bucket(id: "good")]),
        ])
        let reading = try AntigravityUsageMapper.reading(from: document, now: now)
        #expect(reading.windows.map(\.id) == ["good"])
    }
}
