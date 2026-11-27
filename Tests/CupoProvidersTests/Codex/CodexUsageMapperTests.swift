import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The mapping of the usage endpoint’s 200 body, tested without any fetch flow.
@Suite struct CodexUsageMapperTests {
    private let now = TestEnvironment.referenceNow

    /// The expected windows of `codex-wham-usage.json`.
    private var plusWindows: [QuotaWindow] {
        [
            QuotaWindow(
                id: "five_hour", kind: .fiveHour, title: "5-hour window", usedFraction: 0.22,
                resetsAt: Date(timeIntervalSince1970: 1_791_751_107), duration: 18_000
            ),
            QuotaWindow(
                id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.11,
                resetsAt: Date(timeIntervalSince1970: 1_792_295_866), duration: 604_800
            ),
        ]
    }

    private func map(_ json: String) throws -> ProviderReading {
        try CodexUsageMapper.reading(fromUsageBody: Data(json.utf8), now: now)
    }

    /// The error the mapper throws for `json`, or `nil` when it returns a reading.
    private func failure(_ json: String) -> ProviderError? {
        do {
            _ = try map(json)
            return nil
        } catch {
            return error as? ProviderError
        }
    }

    /// A single-window body with the given window object, for the field-level cases.
    private func body(primary window: String, plan: String? = nil, extra: String = "") -> String {
        let planPart = plan.map { #""plan_type":"\#($0)","# } ?? ""
        return #"{\#(planPart)"rate_limit":{"primary_window":\#(window)}\#(extra)}"#
    }

    @Test func plusFixtureMapsEveryValue() throws {
        let reading = try map(CodexFixtures.usage)
        #expect(reading.windows == plusWindows)
        #expect(reading.windows.allSatisfy { $0.group == nil && $0.note == nil && !$0.isDisabled })
        #expect(reading.planName == "Plus")
        #expect(reading.accountLabel == "person@example.com")
        #expect(reading.facts == [UsageFact(label: "Limit resets available", value: "2")])
        #expect(reading.source == .liveAPI)
        #expect(reading.dataAsOf == nil)
    }

    @Test func swappedWindowSlotsGiveTheSameWindows() throws {
        let swapped = #"{"plan_type":"plus","rate_limit":{"primary_window":{"used_percent":11,"limit_window_seconds":604800,"reset_at":1792295866},"secondary_window":{"used_percent":22,"limit_window_seconds":18000,"reset_at":1791751107}}}"#
        let reading = try map(swapped)
        #expect(reading.windows == plusWindows)
        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
    }

    @Test func resetAfterSecondsCountsFromNowWhenResetAtIsAbsent() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":22,"limit_window_seconds":18000,"reset_after_seconds":17086}}}"#
        let reading = try map(json)
        #expect(reading.windows.first?.resetsAt == now.addingTimeInterval(17_086))
    }

    @Test func resetAfterSecondsAlsoAppliesWhenResetAtIsNull() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_after_seconds":60,"reset_at":null}}}"#
        let reading = try map(json)
        #expect(reading.windows.first?.resetsAt == now.addingTimeInterval(60))
    }

    @Test func resetAtWinsOverResetAfterSeconds() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_after_seconds":60,"reset_at":1791751107}}}"#
        let reading = try map(json)
        #expect(reading.windows.first?.resetsAt == Date(timeIntervalSince1970: 1_791_751_107))
    }

    @Test func resetAtCanBeAnISOTimestamp() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_at":"2026-10-11T20:49:59Z"}}}"#
        let reading = try map(json)
        #expect(reading.windows.first?.resetsAt == Date(timeIntervalSince1970: 1_791_751_799))
    }

    @Test func resetAtAcceptsUnixSecondsSentAsText() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_at":"1791751107"}}}"#
        let reading = try map(json)
        #expect(reading.windows.first?.resetsAt == Date(timeIntervalSince1970: 1_791_751_107))
    }

    @Test func resetAtAcceptsUnixMillisecondsAsANumber() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":5,"limit_window_seconds":18000,"reset_at":1791751107000}}}"#
        let reading = try map(json)
        #expect(reading.windows.first?.resetsAt == Date(timeIntervalSince1970: 1_791_751_107))
    }

    @Test func resetInThePastIsKeptAsReported() throws {
        let past = now.addingTimeInterval(-60)
        let json = #"{"rate_limit":{"primary_window":{"used_percent":40,"limit_window_seconds":18000,"reset_at":\#(Int(past.timeIntervalSince1970))}}}"#
        let reading = try map(json)
        #expect(reading.windows.first?.resetsAt == past)
        #expect(reading.windows.first?.usedFraction == 0.4)
    }

    @Test func windowWithoutAResetTimeHasNoResetInstant() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":0,"limit_window_seconds":18000}}}"#
        let reading = try map(json)
        #expect(reading.windows.first?.resetsAt == nil)
    }

    @Test func usedPercentOutsideZeroToHundredIsClamped() throws {
        let over = try map(#"{"rate_limit":{"primary_window":{"used_percent":150,"limit_window_seconds":18000}}}"#)
        #expect(over.windows.first?.usedFraction == 1)
        let under = try map(#"{"rate_limit":{"primary_window":{"used_percent":-5,"limit_window_seconds":18000}}}"#)
        #expect(under.windows.first?.usedFraction == 0)
    }

    @Test func nullWindowIsSkippedAndTheOtherWindowStillCounts() throws {
        let json = #"{"rate_limit":{"primary_window":null,"secondary_window":{"used_percent":11,"limit_window_seconds":604800}}}"#
        let reading = try map(json)
        #expect(reading.windows.map(\.id) == ["weekly"])
    }

    @Test func windowWithoutNumericUsedPercentIsSkipped() throws {
        let text = #"{"rate_limit":{"primary_window":{"used_percent":"lots","limit_window_seconds":18000},"secondary_window":{"used_percent":true,"limit_window_seconds":604800}}}"#
        #expect(failure(text) == .unavailable("This ChatGPT plan reports no Codex limits."))

        let mixed = #"{"rate_limit":{"primary_window":{"limit_window_seconds":18000},"secondary_window":{"used_percent":11,"limit_window_seconds":604800}}}"#
        let reading = try map(mixed)
        #expect(reading.windows.map(\.id) == ["weekly"])
    }

    @Test func missingRateLimitIsUnavailable() {
        #expect(failure(#"{"plan_type":"plus"}"#) == .unavailable("This ChatGPT plan reports no Codex limits."))
    }

    @Test func rateLimitWithoutWindowsIsUnavailable() {
        #expect(failure(#"{"rate_limit":{"primary_window":null,"secondary_window":null}}"#)
            == .unavailable("This ChatGPT plan reports no Codex limits."))
        #expect(failure(#"{"rate_limit":{}}"#) == .unavailable("This ChatGPT plan reports no Codex limits."))
    }

    @Test func bodyThatIsNotJSONIsUnreadable() {
        #expect(failure("<html>Service unavailable</html>") == .invalidResponse("Codex sent a response Cupo could not read."))
        #expect(failure("") == .invalidResponse("Codex sent a response Cupo could not read."))
    }

    @Test func bodyThatIsNotAnObjectIsUnreadable() {
        #expect(failure("[]") == .invalidResponse("Codex sent a response Cupo could not read."))
        #expect(failure("42") == .invalidResponse("Codex sent a response Cupo could not read."))
    }

    @Test func deeplyNestedBodyIsUnreadableWithTheCodexSentence() {
        let nested = String(repeating: "[", count: 500) + String(repeating: "]", count: 500)
        #expect(failure(nested) == .invalidResponse("Codex sent a response Cupo could not read."))
    }

    @Test func planNamesAreCapitalized() throws {
        let window = #"{"used_percent":1,"limit_window_seconds":18000}"#
        let pro = try map(body(primary: window, plan: "pro"))
        #expect(pro.planName == "Pro")
        let upper = try map(body(primary: window, plan: "PLUS"))
        #expect(upper.planName == "Plus")
        let compound = try map(body(primary: window, plan: "self_serve"))
        #expect(compound.planName == "Self_serve")
    }

    @Test func emptyOrAbsentPlanIsNil() throws {
        let window = #"{"used_percent":1,"limit_window_seconds":18000}"#
        let absent = try map(body(primary: window))
        #expect(absent.planName == nil)
        let empty = try map(body(primary: window, plan: ""))
        #expect(empty.planName == nil)
    }

    @Test func emailIsTheAccountLabelUnlessEmpty() throws {
        let labelled = try map(#"{"email":"person@example.com","rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#)
        #expect(labelled.accountLabel == "person@example.com")
        let empty = try map(#"{"email":"  ","rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#)
        #expect(empty.accountLabel == nil)
        let absent = try map(body(primary: #"{"used_percent":1,"limit_window_seconds":18000}"#))
        #expect(absent.accountLabel == nil)
    }

    @Test func zeroOrNegativeLengthCountsAsMissingAndTakesThePositionDefault() throws {
        let zero = try map(#"{"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":0}}}"#)
        #expect(zero.windows.map(\.id) == ["five_hour"])
        let negative = try map(#"{"rate_limit":{"secondary_window":{"used_percent":1,"limit_window_seconds":-3600}}}"#)
        #expect(negative.windows.map(\.id) == ["weekly"])
    }

    @Test func resetCreditsFactNeedsAPositiveCount() throws {
        let none = try map(#"{"rate_limit_reset_credits":{"available_count":0},"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#)
        #expect(none.facts.isEmpty)
        let absent = try map(body(primary: #"{"used_percent":1,"limit_window_seconds":18000}"#))
        #expect(absent.facts.isEmpty)
    }

    @Test func unlimitedCreditsAreReported() throws {
        let json = #"{"credits":{"has_credits":false,"unlimited":true,"balance":"0"},"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#
        let reading = try map(json)
        #expect(reading.facts == [UsageFact(label: "Credits", value: "Unlimited")])
    }

    @Test func creditBalanceIsReportedWhenThereAreCredits() throws {
        let json = #"{"credits":{"has_credits":true,"unlimited":false,"balance":"12.50"},"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#
        let reading = try map(json)
        #expect(reading.facts == [UsageFact(label: "Credits", value: "12.50")])
    }

    @Test func creditBalanceNumberIsFormatted() throws {
        let json = #"{"credits":{"has_credits":true,"balance":7.5},"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#
        let reading = try map(json)
        #expect(reading.facts == [UsageFact(label: "Credits", value: "7.5")])
    }

    @Test func creditBalanceMissingOrEmptyYieldsNoFact() throws {
        let missing = try map(#"{"credits":{"has_credits":true},"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#)
        #expect(missing.facts.isEmpty)
        let empty = try map(#"{"credits":{"has_credits":true,"balance":""},"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#)
        #expect(empty.facts.isEmpty)
        let noCredits = try map(#"{"credits":{"has_credits":false,"unlimited":false,"balance":"0"},"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#)
        #expect(noCredits.facts.isEmpty)
    }

    @Test func factsListResetCreditsBeforeCredits() throws {
        let json = #"{"rate_limit_reset_credits":{"available_count":3},"credits":{"has_credits":true,"balance":"4"},"rate_limit":{"primary_window":{"used_percent":1,"limit_window_seconds":18000}}}"#
        let reading = try map(json)
        #expect(reading.facts == [
            UsageFact(label: "Limit resets available", value: "3"),
            UsageFact(label: "Credits", value: "4"),
        ])
    }

    // MARK: Windows that have not started (P11.4)

    @Test func anUnstartedWindowHasNoResetAndSaysItStartsWithTheNextRequest() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":0,"limit_window_seconds":18000,"reset_after_seconds":18000}}}"#
        let reading = try map(json)
        let window = try #require(reading.windows.first)
        #expect(window.id == "five_hour")
        #expect(window.resetsAt == nil)
        #expect(window.note == WindowNotes.notStarted)
        #expect(window.duration == 18_000)
    }

    @Test func theResetOfAnUnstartedWindowIsNotAResetTimeAtAnyRefresh() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":0,"limit_window_seconds":18000,"reset_after_seconds":18000}}}"#
        let first = try CodexUsageMapper.reading(fromUsageBody: Data(json.utf8), now: now)
        let second = try CodexUsageMapper.reading(fromUsageBody: Data(json.utf8), now: now.addingTimeInterval(180))
        #expect(first.windows.first?.resetsAt == nil)
        #expect(second.windows.first?.resetsAt == nil)
    }

    @Test func anUnstartedWeeklyWindowWithAnAbsoluteResetAWeekAwayHasNoReset() throws {
        let reset = Int(now.addingTimeInterval(604_800).timeIntervalSince1970)
        let json = #"{"rate_limit":{"secondary_window":{"used_percent":0,"limit_window_seconds":604800,"reset_at":\#(reset)}}}"#
        let reading = try map(json)
        let window = try #require(reading.windows.first)
        #expect(window.id == "weekly")
        #expect(window.resetsAt == nil)
        #expect(window.note == WindowNotes.notStarted)
    }

    @Test func aUsedWindowKeepsItsResetEvenWhenItIsAWindowAway() throws {
        let json = #"{"rate_limit":{"primary_window":{"used_percent":4,"limit_window_seconds":18000,"reset_after_seconds":18000}}}"#
        let reading = try map(json)
        let window = try #require(reading.windows.first)
        #expect(window.resetsAt == now.addingTimeInterval(18_000))
        #expect(window.note == nil)
    }
}
