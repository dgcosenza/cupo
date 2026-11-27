import Foundation
import Testing
@testable import CupoCore
@testable import CupoProviders

/// Mapping of the fixture and of the document shapes, on parsed JSON. No process or file is involved.
@Suite struct AntigravityUsageMapperTests {
    private let now = AntigravityFixtures.fixtureNow

    /// The reading the mapper gives for `document` at `moment` (the fixture clock by default).
    private func mapped(_ document: JSONValue, at moment: Date? = nil) throws -> ProviderReading {
        try AntigravityUsageMapper.reading(from: document, now: moment ?? now)
    }

    /// The `ProviderError` the mapper throws for `document`, or `nil` when it returns a reading.
    private func thrownError(_ document: JSONValue) -> ProviderError? {
        do {
            _ = try AntigravityUsageMapper.reading(from: document, now: now)
            return nil
        } catch let error as ProviderError {
            return error
        } catch {
            return nil
        }
    }

    /// The first window of a document that holds one group with `buckets`.
    private func singleWindow(_ buckets: [JSONValue], groupName: String? = "Models", at moment: Date? = nil) throws -> QuotaWindow {
        let reading = try mapped(
            AntigravityDocument.document(groups: [AntigravityDocument.group(name: groupName, buckets: buckets)]),
            at: moment
        )
        return try #require(reading.windows.first)
    }

    /// The window with `id` in the embedded fixture, read at the fixture clock.
    private func fixtureWindow(_ id: String) throws -> QuotaWindow {
        let document = try JSONValue.parse(AntigravityFixtures.usageOutput)
        let reading = try AntigravityUsageMapper.reading(from: document, now: now)
        return try #require(reading.windows.first { $0.id == id })
    }

    // MARK: Fixture

    @Test func fixtureMapsEveryBucketToAWindowInDocumentOrder() throws {
        let document = try JSONValue.parse(AntigravityFixtures.usageOutput)
        let reading = try AntigravityUsageMapper.reading(from: document, now: now)
        #expect(reading.windows.map(\.id) == ["gemini-weekly", "gemini-5h", "3p-weekly", "3p-5h"])
    }

    @Test func fixtureReadingHasNoPlanNoLabelAndTheCLISource() throws {
        let document = try JSONValue.parse(AntigravityFixtures.usageOutput)
        let reading = try AntigravityUsageMapper.reading(from: document, now: now)
        #expect(reading.planName == nil)
        #expect(reading.accountLabel == nil)
        #expect(reading.source == .cliBridge)
        #expect(reading.dataAsOf == nil)
    }

    @Test func fixtureFactsNameTheModelsOfEachGroup() throws {
        let document = try JSONValue.parse(AntigravityFixtures.usageOutput)
        let reading = try AntigravityUsageMapper.reading(from: document, now: now)
        #expect(reading.facts == [
            UsageFact(label: "Gemini Models", value: "Gemini Flash, Gemini Pro"),
            UsageFact(label: "Claude and GPT models", value: "Claude Opus, Claude Sonnet, GPT-OSS"),
        ])
    }

    @Test func geminiWeeklyBucketMapsRemainingToUsedWithItsReset() throws {
        let window = try fixtureWindow("gemini-weekly")
        #expect(window.kind == .weekly)
        #expect(window.title == "Weekly")
        #expect(window.group == "Gemini Models")
        #expect(abs(window.usedFraction - (1 - 0.006201616488397121)) < 1e-12)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_792_152_571))
        #expect(window.duration == 604_800)
        #expect(window.isDisabled == false)
        #expect(window.note == nil)
    }

    @Test func geminiFiveHourBucketAtTheFixtureClockIsNotStarted() throws {
        let window = try fixtureWindow("gemini-5h")
        #expect(window.kind == .fiveHour)
        #expect(window.title == "5-hour window")
        #expect(window.group == "Gemini Models")
        #expect(window.usedFraction == 0)
        #expect(window.resetsAt == nil)
        #expect(window.duration == 18_000)
        #expect(window.isDisabled == false)
        #expect(window.note == "Starts with your next request")
    }

    @Test func claudeWeeklyBucketWithZeroRemainingIsExhausted() throws {
        let window = try fixtureWindow("3p-weekly")
        #expect(window.kind == .weekly)
        #expect(window.title == "Weekly")
        #expect(window.group == "Claude and GPT models")
        #expect(window.usedFraction == 1)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_792_258_073))
        #expect(window.duration == 604_800)
        #expect(window.isDisabled == false)
        #expect(window.note == nil)
    }

    @Test func disabledFiveHourBucketIsADisabledWindowWithNothingUsed() throws {
        let window = try fixtureWindow("3p-5h")
        #expect(window.kind == .fiveHour)
        #expect(window.title == "5-hour window")
        #expect(window.group == "Claude and GPT models")
        #expect(window.usedFraction == 0)
        #expect(window.resetsAt == nil)
        #expect(window.duration == 18_000)
        #expect(window.isDisabled == true)
        #expect(window.note == "Not applicable right now")
    }

    // MARK: Window kinds, titles and lengths

    @Test func dailyBucketIsADailyWindow() throws {
        let window = try singleWindow([AntigravityDocument.bucket(window: "daily")])
        #expect(window.kind == .daily)
        #expect(window.title == "Daily")
        #expect(window.duration == 86_400)
    }

    @Test func weeklyBucketIsAWeeklyWindowWithItsStandardLength() throws {
        let window = try singleWindow([AntigravityDocument.bucket(window: "weekly")])
        #expect(window.kind == .weekly)
        #expect(window.title == "Weekly")
        #expect(window.duration == 604_800)
    }

    @Test func unknownWindowIsACustomWindowTitledByTheBucketName() throws {
        let window = try singleWindow([AntigravityDocument.bucket(name: "Monthly Limit", window: "monthly")])
        #expect(window.kind == .custom)
        #expect(window.title == "Monthly Limit")
        #expect(window.duration == nil)
    }

    @Test func customWindowWithoutANameIsTitledByItsId() throws {
        let window = try singleWindow([AntigravityDocument.bucket(id: "pool-7", name: nil, window: "hourly")])
        #expect(window.kind == .custom)
        #expect(window.title == "pool-7")
        #expect(window.duration == nil)
    }

    @Test func bucketWithoutAWindowValueIsCustom() throws {
        let window = try singleWindow([AntigravityDocument.bucket(name: "Per Minute", window: nil)])
        #expect(window.kind == .custom)
        #expect(window.title == "Per Minute")
        #expect(window.duration == nil)
    }

    // MARK: Identity and groups

    @Test func missingIdFallsBackToGroupNameAndWindow() throws {
        let window = try singleWindow([AntigravityDocument.bucket(id: nil, window: "weekly")], groupName: "Gemini Models")
        #expect(window.id == "Gemini Models-weekly")
    }

    @Test func blankIdIsTreatedAsMissing() throws {
        let window = try singleWindow([AntigravityDocument.bucket(id: "   ", window: "daily")], groupName: "Gemini Models")
        #expect(window.id == "Gemini Models-daily")
    }

    @Test func groupWithoutANameLeavesTheWindowUngrouped() throws {
        let window = try singleWindow([AntigravityDocument.bucket(id: nil, window: "weekly")], groupName: nil)
        #expect(window.group == nil)
        #expect(window.id == "-weekly")
    }

    @Test func windowsOfSeveralGroupsKeepTheirOwnGroupName() throws {
        let document = AntigravityDocument.document(groups: [
            AntigravityDocument.group(name: "First", buckets: [AntigravityDocument.bucket(id: "a", window: "daily")]),
            AntigravityDocument.group(name: "Second", buckets: [AntigravityDocument.bucket(id: "b", window: "daily")]),
        ])
        let reading = try mapped(document)
        #expect(reading.windows.map(\.group) == ["First", "Second"])
        #expect(reading.windows.map(\.id) == ["a", "b"])
    }

    // MARK: Reset times

    @Test func resetTimeAcceptsIsoTextWithFractionAndOffset() throws {
        let window = try singleWindow([AntigravityDocument.bucket(resetTime: .string("2026-10-16T09:09:31.000-03:00"))])
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_792_152_571))
    }

    @Test func resetTimeAcceptsUnixMilliseconds() throws {
        let window = try singleWindow([AntigravityDocument.bucket(resetTime: .number(1_792_152_571_000))])
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_792_152_571))
    }

    @Test func nullResetTimeLeavesTheResetUnknown() throws {
        let window = try singleWindow([AntigravityDocument.bucket(resetTime: .null)])
        #expect(window.resetsAt == nil)
        #expect(window.note == nil)
    }

    @Test func unreadableResetTimeDegradesTheWindowInsteadOfFailingIt() throws {
        let window = try singleWindow([AntigravityDocument.bucket(remaining: .number(0.25), resetTime: .string("soon"))])
        #expect(window.resetsAt == nil)
        #expect(abs(window.usedFraction - 0.75) < 1e-12)
    }

    @Test func resetTimeInThePastIsReportedAsRead() throws {
        let past = Date(timeIntervalSince1970: 1_791_590_400)
        let window = try singleWindow([AntigravityDocument.bucket(window: "weekly", resetTime: AntigravityDocument.seconds(past))])
        #expect(window.resetsAt == past)
    }

    // MARK: Facts

    @Test func groupDescriptionWithoutTheModelsPrefixGivesNoFact() throws {
        let document = AntigravityDocument.document(groups: [
            AntigravityDocument.group(name: "Gemini Models", description: "Shared pool for all models.", buckets: [AntigravityDocument.bucket()]),
        ])
        let reading = try mapped(document)
        #expect(reading.facts.isEmpty)
    }

    @Test func emptyModelListGivesNoFact() throws {
        let document = AntigravityDocument.document(groups: [
            AntigravityDocument.group(name: "Gemini Models", description: "Models within this group:   ", buckets: [AntigravityDocument.bucket()]),
        ])
        let reading = try mapped(document)
        #expect(reading.facts.isEmpty)
    }

    @Test func groupWithoutANameGivesNoFactEvenWithAModelList() throws {
        let document = AntigravityDocument.document(groups: [
            AntigravityDocument.group(name: nil, description: "Models within this group: A, B", buckets: [AntigravityDocument.bucket()]),
        ])
        let reading = try mapped(document)
        #expect(reading.facts.isEmpty)
    }

    // MARK: No windows

    @Test func documentWithoutGroupsIsUnavailable() {
        let document = JSONValue.object(["status": .string("SUCCESS")])
        #expect(thrownError(document) == .unavailable("Antigravity reported no quota for this account."))
    }

    @Test func emptyGroupListIsUnavailable() {
        let document = AntigravityDocument.document(groups: [])
        #expect(thrownError(document) == .unavailable("Antigravity reported no quota for this account."))
    }

    @Test func groupsWhoseBucketsHaveNoNumericFractionAreUnavailable() {
        let document = AntigravityDocument.document(groups: [
            AntigravityDocument.group(buckets: [AntigravityDocument.bucket(remaining: nil), AntigravityDocument.bucket(remaining: .string("n/a"))]),
        ])
        #expect(thrownError(document) == .unavailable("Antigravity reported no quota for this account."))
    }
}
