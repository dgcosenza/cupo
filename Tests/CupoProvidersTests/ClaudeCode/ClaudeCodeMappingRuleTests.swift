import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The rules of the usage mapping, one behaviour per test. Failure sentences are written out literally, so the
/// tests check the wording against docs/PROVIDERS.md and not against the code under test.
@Suite struct ClaudeCodeMappingRuleTests {
    private func reading(_ json: String, planName: String? = nil) throws -> ProviderReading {
        try ClaudeCodeUsageMapper.reading(from: Data(json.utf8), planName: planName)
    }

    private func mappingError(_ json: String) -> (any Error)? {
        do {
            _ = try ClaudeCodeUsageMapper.reading(from: Data(json.utf8), planName: nil)
            return nil
        } catch {
            return error
        }
    }

    // MARK: utilization and clamping

    @Test func integerAndFloatingUtilizationAreBothPercentages() throws {
        let value = try reading(#"{"five_hour":{"utilization":42,"resets_at":"2026-10-11T20:49:59Z"},"seven_day":{"utilization":42.75,"resets_at":null}}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.42,
                                        resetsAt: 1_791_751_799, duration: 18_000),
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.4275,
                                        resetsAt: nil, duration: 604_800),
        ])
    }

    @Test func utilizationOutsideZeroToOneHundredIsClampedByTheWindow() throws {
        let value = try reading(#"{"five_hour":{"utilization":150,"resets_at":"2026-10-11T20:49:59Z"},"seven_day":{"utilization":-5,"resets_at":"2026-10-18T07:59:59Z"}}"#)
        #expect(value.windows.map(\.usedFraction) == [1, 0])
    }

    @Test func absurdlyLargeUtilizationIsClampedWithoutTrapping() throws {
        let value = try reading(#"{"five_hour":{"utilization":1e308,"resets_at":"2026-10-11T20:49:59Z"}}"#)
        #expect(value.windows.map(\.usedFraction) == [1])
    }

    @Test func numericTextUtilizationIsReadAsItsNumber() throws {
        let value = try reading(#"{"seven_day":{"utilization":"12","resets_at":"2026-10-18T07:59:59Z"}}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.12,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    @Test func aFieldWithoutNumericUtilizationIsDroppedWhileTheOthersStay() throws {
        let value = try reading(#"{"five_hour":{"utilization":null,"resets_at":"2026-10-11T20:49:59Z"},"seven_day":{"utilization":10,"resets_at":"2026-10-18T07:59:59Z"}}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.1,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    @Test func fieldsWithoutNumericUtilizationProduceNoWindowAndTheAccountReportsNoLimits() {
        let error = mappingError(#"{"five_hour":{"utilization":null,"resets_at":"2026-10-11T20:49:59Z"},"seven_day":{"resets_at":"2026-10-18T07:59:59Z"},"seven_day_opus":{"utilization":true},"seven_day_sonnet":{"utilization":"lots"}}"#)
        #expect((error as? ProviderError) == ProviderError.unavailable("This Claude account reports no usage limits."))
    }

    // MARK: reset times and the not-started note

    @Test func nullResetWithNoUsageHasTheNotStartedNote() throws {
        let value = try reading(#"{"five_hour":{"utilization":0,"resets_at":null}}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0,
                                        resetsAt: nil, duration: 18_000, note: "Starts with your next request"),
        ])
    }

    @Test func nullResetWithUsageHasNoNote() throws {
        let value = try reading(#"{"five_hour":{"utilization":12,"resets_at":null}}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.12,
                                        resetsAt: nil, duration: 18_000),
        ])
    }

    @Test func unparseableResetWithUsageIsUnknownAndHasNoNote() throws {
        let value = try reading(#"{"five_hour":{"utilization":5,"resets_at":"soon"}}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.05,
                                        resetsAt: nil, duration: 18_000),
        ])
    }

    @Test func unparseableResetWithNoUsageIsNotTheNullResetOfAWindowThatHasNotStarted() throws {
        let value = try reading(#"{"five_hour":{"utilization":0,"resets_at":"soon"}}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0,
                                        resetsAt: nil, duration: 18_000),
        ])
    }

    @Test func aMissingResetKeyWithNoUsageHasTheNotStartedNote() throws {
        let value = try reading(#"{"five_hour":{"utilization":0}}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0,
                                        resetsAt: nil, duration: 18_000, note: "Starts with your next request"),
        ])
    }

    @Test func resetTimeInThePastIsKeptAsReported() throws {
        let value = try reading(#"{"five_hour":{"utilization":80,"resets_at":"2020-01-01T00:00:00Z"}}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.8,
                                        resetsAt: 1_577_836_800, duration: 18_000),
        ])
    }

    // MARK: unrelated keys

    @Test func unrelatedTopLevelKeysProduceNoWindowsAlongsideTheStandardOnes() throws {
        let value = try reading(#"{"five_hour":{"utilization":7,"resets_at":"2026-10-11T20:49:59Z"},"iguana_necktie":{"utilization":100,"resets_at":"2026-11-05T07:59:00+00:00"},"tangelo":{"utilization":50,"resets_at":"2026-11-05T07:59:00+00:00"}}"#)
        #expect(value.windows.map(\.id) == ["five_hour"])
    }

    @Test func unrelatedTopLevelKeysAloneProduceNoWindowsAndNoReading() {
        let error = mappingError(#"{"iguana_necktie":{"utilization":100,"resets_at":"2026-11-05T07:59:00+00:00"},"tangelo":{"utilization":50},"omelette_promotional":{"utilization":10},"seven_day_oauth_apps":{"utilization":30}}"#)
        #expect((error as? ProviderError) == ProviderError.unavailable("This Claude account reports no usage limits."))
    }

    // MARK: the limits fallback

    @Test func limitsFallbackMapsSessionWeeklyAndScopedWeeklyEntries() throws {
        let value = try reading(#"{"limits":[{"kind":"session","group":"session","percent":12,"resets_at":"2026-10-11T20:49:59Z","scope":null},{"kind":"weekly_all","group":"weekly","percent":34,"resets_at":"2026-10-18T07:59:59Z","scope":null},{"kind":"weekly_model","group":"weekly","percent":56,"resets_at":"2026-10-18T07:59:59Z","scope":"sonnet"},{"kind":"credits","group":"credits","percent":9,"resets_at":"2026-10-18T07:59:59Z","scope":null}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.12,
                                        resetsAt: 1_791_751_799, duration: 18_000),
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.34,
                                        resetsAt: 1_792_310_399, duration: 604_800),
            ClaudeCodeWindowExpectation(id: "weekly_sonnet", kind: .weekly, title: "Weekly · Sonnet", used: 0.56,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    @Test func theLimitsArrayDecidesWhenTheNamedFieldsAreReportedToo() throws {
        // The limits array is the provider’s own list, so its 90% session limit replaces the named field's 10%.
        let value = try reading(#"{"five_hour":{"utilization":10,"resets_at":"2026-10-11T20:49:59Z"},"limits":[{"kind":"session","group":"session","percent":90,"resets_at":"2026-10-11T20:49:59Z"},{"kind":"weekly_all","group":"weekly","percent":80,"resets_at":"2026-10-18T07:59:59Z"}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.9,
                                        resetsAt: 1_791_751_799, duration: 18_000),
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.8,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    @Test func namedFieldsAreReadWhenTheLimitsArrayYieldsNoWindow() throws {
        let value = try reading(#"{"five_hour":{"utilization":7,"resets_at":"2026-10-11T20:49:59Z"},"limits":[{"kind":"credits","group":"credits","percent":1}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.07,
                                        resetsAt: 1_791_751_799, duration: 18_000),
        ])
    }

    @Test func anUnstartedLimitInTheLimitsArrayHasTheNotStartedNoteAndNoReset() throws {
        // The limits array keeps today's treatment of a window that has not started: a null reset and nothing used.
        let value = try reading(#"{"limits":[{"kind":"session","group":"session","percent":0,"resets_at":null},{"kind":"weekly_all","group":"weekly","percent":10,"resets_at":"2026-10-18T07:59:59Z"}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0,
                                        resetsAt: nil, duration: 18_000, note: "Starts with your next request"),
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.1,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    @Test func limitsEntryWithoutPercentIsSkipped() throws {
        let value = try reading(#"{"limits":[{"kind":"session","group":"session","resets_at":"2026-10-11T20:49:59Z"},{"kind":"weekly_all","group":"weekly","percent":20,"resets_at":"2026-10-18T07:59:59Z"}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "weekly", kind: .weekly, title: "Weekly", used: 0.2,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    @Test func firstLimitEntryWinsWhenTwoNameTheSameWindow() throws {
        let value = try reading(#"{"limits":[{"kind":"session","group":"session","percent":30,"resets_at":"2026-10-11T20:49:59Z"},{"kind":"session","group":"session","percent":70,"resets_at":"2026-10-11T20:49:59Z"}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.3,
                                        resetsAt: 1_791_751_799, duration: 18_000),
        ])
    }

    @Test func weeklyLimitWithoutAScopeIsNamedByItsKindInTitleCase() throws {
        let value = try reading(#"{"limits":[{"kind":"weekly_model","group":"weekly","percent":5,"resets_at":"2026-10-18T07:59:59Z"}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "weekly_weekly_model", kind: .weekly, title: "Weekly · Weekly Model", used: 0.05,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    @Test func aScopeOfSeveralWordsIsTitleCasedAndKeepsItsId() throws {
        let value = try reading(#"{"limits":[{"kind":"weekly_model","group":"weekly","scope":"claude_design","percent":30,"resets_at":"2026-10-18T07:59:59Z"}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "weekly_claude_design", kind: .weekly, title: "Weekly · Claude Design", used: 0.3,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    @Test func modelWeeklyWindowIsKeptWhenTheLimitsArrayYieldsNothing() throws {
        let value = try reading(#"{"seven_day_opus":{"utilization":50,"resets_at":"2026-10-18T07:59:59Z"},"limits":[{"kind":"credits","group":"credits","percent":1}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "weekly_opus", kind: .weekly, title: "Weekly · Opus", used: 0.5,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    @Test func theLimitsArrayDecidesSoANamedModelFieldIsNotAddedToIt() throws {
        // Once the limits array yields windows, it is the whole list: the named opus field is not a window of its own.
        let value = try reading(#"{"seven_day_opus":{"utilization":88,"resets_at":"2026-10-18T07:59:59Z"},"limits":[{"kind":"session","group":"session","percent":45,"resets_at":"2026-10-11T20:49:59Z"}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.45,
                                        resetsAt: 1_791_751_799, duration: 18_000),
        ])
    }

    @Test func theLimitsEntryOfAModelWindowDecidesItsUsage() throws {
        let value = try reading(#"{"seven_day_opus":{"utilization":88,"resets_at":"2026-10-18T07:59:59Z"},"limits":[{"kind":"session","group":"session","percent":45,"resets_at":"2026-10-11T20:49:59Z"},{"kind":"weekly_model","group":"weekly","scope":"opus","percent":10,"resets_at":"2026-10-18T07:59:59Z"}]}"#)
        expectClaudeWindows(value.windows, [
            ClaudeCodeWindowExpectation(id: "five_hour", kind: .fiveHour, title: "5-hour window", used: 0.45,
                                        resetsAt: 1_791_751_799, duration: 18_000),
            ClaudeCodeWindowExpectation(id: "weekly_opus", kind: .weekly, title: "Weekly · Opus", used: 0.10,
                                        resetsAt: 1_792_310_399, duration: 604_800),
        ])
    }

    // MARK: weekly usage by product

    @Test func theBreakdownFactListsOnlyTheProductsAboveZeroInTheOrderGiven() throws {
        let value = try reading(#"{"five_hour":{"utilization":5,"resets_at":"2026-10-11T20:49:59Z"},"seven_day_breakdown":{"rows":[{"key":"claude_code","display_name":"Claude Code","percent":60},{"key":"chat","display_name":"Chats","percent":0},{"key":"cowork","display_name":"Cowork","percent":40}]}}"#)
        #expect(value.facts == [UsageFact(label: "Weekly usage by product", value: "Claude Code 60% · Cowork 40%")])
    }

    @Test func aBreakdownWithNoProductAboveZeroAddsNoFact() throws {
        let value = try reading(#"{"five_hour":{"utilization":5,"resets_at":"2026-10-11T20:49:59Z"},"seven_day_breakdown":{"rows":[{"display_name":"Claude Code","percent":0},{"display_name":"Chats","percent":-3}]}}"#)
        #expect(value.facts.isEmpty)
    }

    @Test func aShareThatRoundsToZeroButIsAboveZeroReadsLessThanOne() throws {
        let value = try reading(#"{"five_hour":{"utilization":5,"resets_at":"2026-10-11T20:49:59Z"},"seven_day_breakdown":{"rows":[{"display_name":"Claude Code","percent":99.6},{"display_name":"Other","percent":0.4}]}}"#)
        #expect(value.facts == [UsageFact(label: "Weekly usage by product", value: "Claude Code 100% · Other <1%")])
    }

    @Test func aProductWithoutANameTakesItsKeyInTitleCaseOrIsLeftOut() throws {
        let value = try reading(#"{"five_hour":{"utilization":5,"resets_at":"2026-10-11T20:49:59Z"},"seven_day_breakdown":{"rows":[{"key":"claude_design","percent":20},{"percent":50}]}}"#)
        #expect(value.facts == [UsageFact(label: "Weekly usage by product", value: "Claude Design 20%")])
    }

    @Test func theBreakdownFactComesBeforeTheExtraUsageFact() throws {
        let value = try reading(#"{"five_hour":{"utilization":5,"resets_at":"2026-10-11T20:49:59Z"},"seven_day_breakdown":{"rows":[{"display_name":"Claude Code","percent":100}]},"extra_usage":{"is_enabled":true,"utilization":25}}"#)
        #expect(value.facts == [
            UsageFact(label: "Weekly usage by product", value: "Claude Code 100%"),
            UsageFact(label: "Extra usage", value: "25% of the monthly limit used"),
        ])
    }

    @Test func aBreakdownWithoutRowsAddsNoFact() throws {
        let value = try reading(#"{"five_hour":{"utilization":5,"resets_at":"2026-10-11T20:49:59Z"},"seven_day_breakdown":null}"#)
        #expect(value.facts.isEmpty)
    }

    // MARK: extra usage

    @Test func enabledExtraUsageWithoutAUtilizationSaysEnabled() throws {
        let value = try reading(#"{"five_hour":{"utilization":1,"resets_at":"2026-10-11T20:49:59Z"},"extra_usage":{"is_enabled":true,"utilization":null}}"#)
        #expect(value.facts == [UsageFact(label: "Extra usage", value: "Enabled")])
    }

    @Test func extraUsageUtilizationIsRoundedToAWholePercent() throws {
        let value = try reading(#"{"five_hour":{"utilization":1,"resets_at":"2026-10-11T20:49:59Z"},"extra_usage":{"is_enabled":true,"utilization":25.6}}"#)
        #expect(value.facts == [UsageFact(label: "Extra usage", value: "26% of the monthly limit used")])
    }

    @Test func extraUsageAboveAThousandPercentIsWrittenWithoutGrouping() throws {
        // An interpolated Int is formatted with the locale's grouping ("1.234"), so the count must be written as text.
        let value = try reading(#"{"five_hour":{"utilization":1,"resets_at":"2026-10-11T20:49:59Z"},"extra_usage":{"is_enabled":true,"utilization":1234}}"#)
        #expect(value.facts == [UsageFact(label: "Extra usage", value: "1234% of the monthly limit used")])
    }

    @Test func absurdExtraUsageUtilizationStillMapsWithoutTrapping() throws {
        let value = try reading(#"{"five_hour":{"utilization":1,"resets_at":"2026-10-11T20:49:59Z"},"extra_usage":{"is_enabled":true,"utilization":1e30}}"#)
        #expect(value.facts == [UsageFact(label: "Extra usage", value: "Enabled")])
    }

    @Test func extraUsageFlagIsOnlyEnabledByABooleanTrue() throws {
        let value = try reading(#"{"five_hour":{"utilization":1,"resets_at":"2026-10-11T20:49:59Z"},"extra_usage":{"is_enabled":"true","utilization":40}}"#)
        #expect(value.facts.isEmpty)
    }

    // MARK: bodies that cannot be read

    @Test func bodiesThatAreNotJSONObjectsAreUnreadable() {
        let unreadable = ProviderError.invalidResponse("Claude Code sent a response Cupo could not read.")
        for body in ["not json", "", "[]", "\"text\"", "42", #"{"five_hour":"#] {
            #expect((mappingError(body) as? ProviderError) == unreadable)
        }
    }

    @Test func anEmptyObjectReportsNoLimits() {
        #expect((mappingError("{}") as? ProviderError) == ProviderError.unavailable("This Claude account reports no usage limits."))
    }
}
