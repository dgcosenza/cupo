import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The pure mapping of `retrieveUserQuota` and `loadCodeAssist` payloads, with no I/O.
@Suite struct GeminiCLIUsageMapperTests {
    private let now = TestEnvironment.referenceNow
    /// 2026-10-12T07:00:00Z, the reset time of every bucket in the quota fixture.
    private let fixtureReset = Date(timeIntervalSince1970: 1_791_788_400)

    private func windows(_ json: String, now: Date? = nil) throws -> [QuotaWindow] {
        let payload = try JSONValue.parse(json)
        return GeminiCLIUsageMapper.windows(fromQuota: payload, now: now ?? self.now)
    }

    /// The provider error a synchronous mapping throws, or `nil` after recording any other outcome.
    private func thrownProviderError<T>(_ body: () throws -> T) -> ProviderError? {
        do {
            _ = try body()
            return nil
        } catch let error as ProviderError {
            return error
        } catch {
            Issue.record("Unexpected error: \(error)")
            return nil
        }
    }

    // MARK: Quota fixture

    @Test func quotaFixtureMapsToFourDailyWindows() throws {
        let windows = try windows(GeminiCLIFixtures.retrieveUserQuota)
        #expect(windows.map(\.id) == [
            "model:gemini-2.5-pro",
            "model:gemini-2.5-flash",
            "model:gemini-3-pro-preview",
            "model:gemini-2.5-flash-lite",
        ])
        #expect(windows.map(\.title) == [
            "Gemini 2.5 Pro",
            "Gemini 2.5 Flash",
            "Gemini 3 Pro Preview",
            "Gemini 2.5 Flash Lite",
        ])
        #expect(windows.map(\.kind) == [.daily, .daily, .daily, .daily])
        #expect(windows.map(\.duration) == [86_400, 86_400, 86_400, 86_400])
        let resets = windows.map(\.resetsAt)
        #expect(resets == [fixtureReset, fixtureReset, fixtureReset, fixtureReset])
        #expect(windows.allSatisfy { $0.group == nil && !$0.isDisabled && $0.note == nil })
    }

    @Test func quotaFixtureUsageIsOneMinusRemainingAndAbsentFractionIsFullyUsed() throws {
        let windows = try windows(GeminiCLIFixtures.retrieveUserQuota)
        let used = windows.map(\.usedFraction)
        #expect(used.count == 4)
        #expect(abs(used[0] - 0.07) < 1e-9)
        #expect(used[1] == 0)
        #expect(abs(used[2] - 0.6) < 1e-9)
        // The fourth bucket has a reset time but no remaining fraction: the service omits zero values.
        #expect(used[3] == 1)
    }

    @Test func serviceResetTimeIsTheInstantTheFixtureNames() {
        #expect(FlexibleDateParser.parse("2026-10-12T07:00:00Z") == fixtureReset)
    }

    // MARK: Titles and names

    @Test func prettyNamesSplitOnHyphensCapitalizeWordsAndKeepNumbers() {
        #expect(GeminiCLIUsageMapper.prettyName("gemini-2.5-pro") == "Gemini 2.5 Pro")
        #expect(GeminiCLIUsageMapper.prettyName("gemini-3-pro-preview") == "Gemini 3 Pro Preview")
        #expect(GeminiCLIUsageMapper.prettyName("gemini-2.5-flash-lite") == "Gemini 2.5 Flash Lite")
        #expect(GeminiCLIUsageMapper.prettyName("gemini-2.0-flash-001") == "Gemini 2.0 Flash 001")
        #expect(GeminiCLIUsageMapper.prettyName("gemini--pro") == "Gemini Pro")
        #expect(GeminiCLIUsageMapper.prettyName("gemini-PRO") == "Gemini PRO")
        #expect(GeminiCLIUsageMapper.prettyName("---") == "---")
    }

    @Test func titleNamesOneOrTwoModelsAndCountsTheRestOfMore() {
        #expect(GeminiCLIUsageMapper.title(for: ["gemini-2.5-pro"]) == "Gemini 2.5 Pro")
        #expect(GeminiCLIUsageMapper.title(for: ["gemini-2.5-pro", "gemini-2.5-flash"]) == "Gemini 2.5 Pro, Gemini 2.5 Flash")
        #expect(GeminiCLIUsageMapper.title(for: ["gemini-2.5-pro", "gemini-2.5-flash", "gemini-3-pro-preview"]) == "Gemini 2.5 Pro + 2 more")
        let four = ["gemini-2.5-pro", "gemini-2.5-flash", "gemini-3-pro-preview", "gemini-2.5-flash-lite"]
        #expect(GeminiCLIUsageMapper.title(for: four) == "Gemini 2.5 Pro + 3 more")
    }

    // MARK: Grouping

    @Test func bucketsWithTheSameFractionAndResetShareOneWindowInOrderOfAppearance() throws {
        let json = #"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-3-pro-preview","remainingFraction":0.2,"resetTime":"2026-10-12T07:00:00Z"}]}"#
        let windows = try windows(json)
        #expect(windows.map(\.id) == ["model:gemini-2.5-flash", "model:gemini-3-pro-preview"])
        #expect(windows.map(\.title) == ["Gemini 2.5 Pro, Gemini 2.5 Flash", "Gemini 3 Pro Preview"])
        #expect(abs(windows[0].usedFraction - 0.5) < 1e-9)
        #expect(abs(windows[1].usedFraction - 0.8) < 1e-9)
    }

    @Test func threeModelsOfOneLimitGetTheAlphabeticallyFirstIdAndACountedTitle() throws {
        let json = #"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash-lite","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"}]}"#
        let windows = try windows(json)
        #expect(windows.count == 1)
        #expect(windows.first?.id == "model:gemini-2.5-flash")
        #expect(windows.first?.title == "Gemini 2.5 Pro + 2 more")
    }

    @Test func fractionsRoundedToFourDecimalsShareAWindow() throws {
        let json = #"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.93001,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash","remainingFraction":0.93004,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash-lite","remainingFraction":0.93006,"resetTime":"2026-10-12T07:00:00Z"}]}"#
        let windows = try windows(json)
        #expect(windows.map(\.id) == ["model:gemini-2.5-flash", "model:gemini-2.5-flash-lite"])
        #expect(windows.map(\.title) == ["Gemini 2.5 Pro, Gemini 2.5 Flash", "Gemini 2.5 Flash Lite"])
        #expect(abs(windows[0].usedFraction - 0.06999) < 1e-9)
    }

    @Test func sameFractionWithDifferentResetsFormSeparateWindows() throws {
        let json = #"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash","remainingFraction":0.5,"resetTime":"2026-10-13T07:00:00Z"}]}"#
        let windows = try windows(json)
        #expect(windows.map(\.id) == ["model:gemini-2.5-pro", "model:gemini-2.5-flash"])
    }

    @Test func groupsKeepTheOrderOfFirstAppearanceAcrossNonAdjacentBuckets() throws {
        let json = #"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.3,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash","remainingFraction":0.9,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-pro","remainingFraction":0.3,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash-lite","remainingFraction":0.3,"resetTime":"2026-10-12T07:00:00Z"}]}"#
        let windows = try windows(json)
        #expect(windows.map(\.id) == ["model:gemini-2.5-flash-lite", "model:gemini-2.5-flash"])
        #expect(windows.map(\.title) == ["Gemini 2.5 Pro, Gemini 2.5 Flash Lite", "Gemini 2.5 Flash"])
    }

    @Test func aModelRepeatedInOneLimitIsListedOnce() throws {
        let json = #"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-pro","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"}]}"#
        let windows = try windows(json)
        #expect(windows.count == 1)
        #expect(windows.first?.title == "Gemini 2.5 Pro")
    }

    @Test func aModelInTwoLimitsGetsDistinctWindowIds() throws {
        let json = #"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-pro","remainingFraction":0.8,"resetTime":"2026-10-12T07:00:00Z"}]}"#
        let windows = try windows(json)
        #expect(windows.map(\.id) == ["model:gemini-2.5-pro", "model:gemini-2.5-pro#2"])
        #expect(windows.map(\.title) == ["Gemini 2.5 Pro", "Gemini 2.5 Pro"])
    }

    // MARK: Kind and duration

    @Test func aResetWithinTwentySixHoursIsDailyAndLaterIsCustom() throws {
        // now is 1_791_734_000. 26 hours after it is 1_791_827_600.
        let json = #"{"buckets":[{"modelId":"a-daily","remainingFraction":0.5,"resetTime":1791827600},{"modelId":"b-custom","remainingFraction":0.5,"resetTime":1791827601},{"modelId":"c-no-reset","remainingFraction":0.5},{"modelId":"d-past","remainingFraction":0.5,"resetTime":1791730400}]}"#
        let windows = try windows(json)
        #expect(windows.map(\.kind) == [.daily, .custom, .custom, .daily])
        #expect(windows.map(\.duration) == [86_400, nil, nil, 86_400])
        #expect(windows[2].resetsAt == nil)
    }

    // MARK: Buckets that are skipped or degraded

    @Test func bucketsWithoutAModelOrWithNeitherFractionNorUsableResetAreSkipped() throws {
        let json = #"{"buckets":[{"remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"","remainingFraction":0.5,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-pro"},{"modelId":"gemini-2.5-flash","resetTime":"not a date"},{"modelId":"gemini-3-pro-preview","remainingFraction":0.25,"resetTime":"not a date"}]}"#
        let windows = try windows(json)
        #expect(windows.count == 1)
        #expect(windows.first?.id == "model:gemini-3-pro-preview")
        #expect(abs((windows.first?.usedFraction ?? -1) - 0.75) < 1e-9)
        #expect(windows.first?.resetsAt == nil)
        #expect(windows.first?.kind == .custom)
    }

    @Test func fractionsAreReadFromStringsAndClampedIntoTheUnitInterval() throws {
        let json = #"{"buckets":[{"modelId":"gemini-2.5-pro","remainingFraction":"0.25","resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-2.5-flash","remainingFraction":1.7,"resetTime":"2026-10-12T07:00:00Z"},{"modelId":"gemini-3-pro-preview","remainingFraction":-0.3,"resetTime":"2026-10-12T07:00:00Z"}]}"#
        let windows = try windows(json)
        #expect(windows.count == 3)
        #expect(abs(windows[0].usedFraction - 0.75) < 1e-9)
        #expect(windows[1].usedFraction == 0)
        #expect(windows[2].usedFraction == 1)
    }

    @Test func payloadWithoutBucketsYieldsNoWindows() throws {
        #expect(try windows("{}").isEmpty)
        #expect(try windows(#"{"buckets":[]}"#).isEmpty)
        #expect(try windows(#"{"buckets":"unexpected"}"#).isEmpty)
    }

    // MARK: loadCodeAssist

    @Test func loadFixtureGivesThePaidTierAndTheProject() throws {
        let payload = try JSONValue.parse(GeminiCLIFixtures.loadCodeAssist)
        let loaded = try GeminiCLIUsageMapper.account(fromLoad: payload)
        #expect(loaded.planName == "Google AI Pro")
        #expect(loaded.project == "example-project-123456")
    }

    @Test func planFallsBackToTheCurrentTierWhenThereIsNoPaidTier() throws {
        let payload = try JSONValue.parse(#"{"currentTier":{"name":"Gemini Code Assist for individuals"},"cloudaicompanionProject":"project-a"}"#)
        let loaded = try GeminiCLIUsageMapper.account(fromLoad: payload)
        #expect(loaded.planName == "Gemini Code Assist for individuals")
    }

    @Test func planIsNilWhenNoTierHasAName() throws {
        let payload = try JSONValue.parse(#"{"currentTier":{},"paidTier":{"name":""},"cloudaicompanionProject":"project-a"}"#)
        let loaded = try GeminiCLIUsageMapper.account(fromLoad: payload)
        #expect(loaded.planName == nil)
    }

    @Test func projectMayBeAnObjectWithAnId() throws {
        let payload = try JSONValue.parse(#"{"currentTier":{"name":"Plan"},"cloudaicompanionProject":{"id":"project-from-object"}}"#)
        let loaded = try GeminiCLIUsageMapper.account(fromLoad: payload)
        #expect(loaded.project == "project-from-object")
    }

    @Test func noCurrentTierIsUnavailableEvenWhenAProjectIsPresent() throws {
        let noTier = try JSONValue.parse(GeminiCLIFixtures.loadCodeAssistNoTier)
        let nullTier = try JSONValue.parse(#"{"currentTier":null,"cloudaicompanionProject":"project-a"}"#)
        let noTierError = thrownProviderError { try GeminiCLIUsageMapper.account(fromLoad: noTier) }
        let nullTierError = thrownProviderError { try GeminiCLIUsageMapper.account(fromLoad: nullTier) }
        #expect(noTierError == .unavailable(GeminiCLIMessage.noPlan))
        #expect(nullTierError == .unavailable(GeminiCLIMessage.noPlan))
    }

    @Test func missingOrBlankProjectIsUnavailable() throws {
        let missing = try JSONValue.parse(#"{"currentTier":{"name":"Plan"}}"#)
        let blank = try JSONValue.parse(#"{"currentTier":{"name":"Plan"},"cloudaicompanionProject":"   "}"#)
        let emptyObject = try JSONValue.parse(#"{"currentTier":{"name":"Plan"},"cloudaicompanionProject":{"name":"no id"}}"#)
        let missingError = thrownProviderError { try GeminiCLIUsageMapper.account(fromLoad: missing) }
        let blankError = thrownProviderError { try GeminiCLIUsageMapper.account(fromLoad: blank) }
        let objectError = thrownProviderError { try GeminiCLIUsageMapper.account(fromLoad: emptyObject) }
        #expect(missingError == .unavailable(GeminiCLIMessage.noProject))
        #expect(blankError == .unavailable(GeminiCLIMessage.noProject))
        #expect(objectError == .unavailable(GeminiCLIMessage.noProject))
    }
}
