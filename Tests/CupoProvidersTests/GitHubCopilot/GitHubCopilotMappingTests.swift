import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The mapping of the allowance document, checked on hand-written bodies: which allowances become windows, how their figures
/// are read, how the plan, the login and the renewal are read, and which bodies cannot be read at all.
@Suite struct GitHubCopilotMappingTests {
    private let unreadable = ProviderError.invalidResponse("GitHub sent a response Cupo could not read.")

    /// One limited chat allowance: 200 in the period, 125 left, 62.5% left.
    private let limitedChat = #"{"unlimited":false,"has_quota":true,"entitlement":200,"remaining":125,"percent_remaining":62.5}"#
    /// One limited completions allowance with everything left.
    private let limitedCompletions = #"{"unlimited":false,"has_quota":true,"entitlement":2000,"remaining":2000,"percent_remaining":100.0}"#
    /// One limited premium allowance: 300 in the period, 210 left.
    private let limitedPremium = #"{"unlimited":false,"has_quota":true,"entitlement":300,"remaining":210,"percent_remaining":70.0}"#

    /// The reading of `json`, which the tests expect to be readable.
    private func map(_ json: String) throws -> ProviderReading {
        try GitHubCopilotUsageMapper.reading(fromBody: Data(json.utf8))
    }

    /// The provider error that mapping `json` throws, or `nil` when it returns a reading.
    private func failure(_ json: String) -> ProviderError? {
        do {
            _ = try map(json)
            return nil
        } catch {
            return error as? ProviderError
        }
    }

    /// A document with the given `quota_snapshots` object, the free-plan fields and a renewal on 1 November 2026.
    private func document(_ snapshots: String) -> String {
        #"{"copilot_plan":"individual","access_type_sku":"plus_monthly_subscriber_quota","login":"octo-example","quota_reset_date_utc":"2026-11-01T00:00:00.000Z","quota_snapshots":\#(snapshots)}"#
    }

    /// A `quota_snapshots` object of the given keys and entries, in the order given.
    private func snapshots(_ entries: (String, String)...) -> String {
        "{" + entries.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",") + "}"
    }

    /// The UTC instant of midnight on the given date.
    private func utc(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date.distantPast
    }

    // MARK: Bodies that cannot be read

    @Test func aBodyThatIsNotJSONIsUnreadable() {
        #expect(failure("<html>Unavailable</html>") == unreadable)
        #expect(failure("") == unreadable)
    }

    @Test func aJSONArrayIsUnreadable() {
        #expect(failure("[]") == unreadable)
    }

    @Test func aRootThatIsNotAnObjectIsUnreadable() {
        #expect(failure("42") == unreadable)
        #expect(failure("\"text\"") == unreadable)
    }

    @Test func aBodyWithoutAnAllowanceListIsUnreadable() {
        #expect(failure(#"{"login":"octo-example"}"#) == unreadable)
    }

    @Test func anAllowanceListThatIsNotAnObjectIsUnreadable() {
        #expect(failure(#"{"quota_snapshots":[]}"#) == unreadable)
        #expect(failure(#"{"quota_snapshots":"unexpected"}"#) == unreadable)
    }

    // MARK: Plans without a limited allowance

    @Test func aPlanWithNoAllowanceAtAllHasNoWindowsAndSaysNone() throws {
        let reading = try map(#"{"copilot_plan":"individual","quota_snapshots":{}}"#)
        #expect(reading.windows.isEmpty)
        #expect(reading.facts == [UsageFact(label: "Allowances", value: "None on this plan")])
    }

    @Test func anUnlimitedAllowanceGivesNoWindowAndSaysUnlimited() throws {
        let reading = try map(document(snapshots(("chat", #"{"unlimited":true,"has_quota":true,"entitlement":0}"#))))
        #expect(reading.windows.isEmpty)
        #expect(reading.facts == [UsageFact(label: "Allowances", value: "Unlimited on this plan")])
    }

    @Test func unlimitedAndSkippedAllowancesGiveUnlimitedOnThisPlan() throws {
        let reading = try map(document(snapshots(
            ("chat", #"{"unlimited":true}"#),
            ("completions", #"{"has_quota":false,"entitlement":100}"#)
        )))
        #expect(reading.windows.isEmpty)
        #expect(reading.facts == [UsageFact(label: "Allowances", value: "Unlimited on this plan")])
    }

    @Test func aPlanWithOnlySkippedAllowancesSaysNone() throws {
        let reading = try map(document(snapshots(("premium_interactions", #"{"has_quota":false,"entitlement":0}"#))))
        #expect(reading.windows.isEmpty)
        #expect(reading.facts == [UsageFact(label: "Allowances", value: "None on this plan")])
    }

    @Test func aReadingWithAWindowHasNoFact() throws {
        let reading = try map(document(snapshots(("chat", limitedChat))))
        #expect(reading.windows.map(\.id) == ["chat"])
        #expect(reading.facts.isEmpty)
    }

    // MARK: Which allowances limit something

    @Test func anAllowanceWithoutQuotaIsSkipped() throws {
        let reading = try map(document(snapshots(("chat", #"{"has_quota":false,"entitlement":200,"remaining":125}"#))))
        #expect(reading.windows.isEmpty)
    }

    @Test func anAllowanceWithoutAQuotaFlagIsLimited() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200,"remaining":125}"#))))
        #expect(reading.windows.map(\.id) == ["chat"])
    }

    @Test func anAllowanceWithAZeroEntitlementIsSkipped() throws {
        let reading = try map(document(snapshots(("chat", #"{"has_quota":true,"entitlement":0,"remaining":0}"#))))
        #expect(reading.windows.isEmpty)
    }

    @Test func anAllowanceWithANegativeEntitlementIsSkipped() throws {
        let reading = try map(document(snapshots(("chat", #"{"has_quota":true,"entitlement":-5,"remaining":-5}"#))))
        #expect(reading.windows.isEmpty)
    }

    @Test func anAllowanceWithoutAnEntitlementIsSkipped() throws {
        let reading = try map(document(snapshots(("chat", #"{"has_quota":true,"remaining":125}"#))))
        #expect(reading.windows.isEmpty)
    }

    @Test func aLimitedAllowanceIsNotUnlimitedWhenItsFlagSaysFalse() throws {
        let reading = try map(document(snapshots(("chat", limitedChat))))
        #expect(reading.windows.map(\.id) == ["chat"])
    }

    @Test func anEntryThatIsNotAnObjectIsSkipped() throws {
        let reading = try map(document(snapshots(("chat", "5"), ("completions", limitedCompletions))))
        #expect(reading.windows.map(\.id) == ["completions"])
    }

    // MARK: Figures

    @Test func aLimitedAllowanceWithoutAnyFigureIsLeftOutAndSaysNothing() throws {
        // A provider reports a window only with a current reading: no figure means no window, and never a zero.
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200}"#))))
        #expect(reading.windows.isEmpty)
        #expect(reading.facts.isEmpty)
    }

    @Test func anAllowanceWithoutFiguresDoesNotHideTheOthers() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200}"#), ("completions", limitedCompletions))))
        #expect(reading.windows.map(\.id) == ["completions"])
        #expect(reading.windows.allSatisfy { $0.hasCurrentReading })
    }

    @Test func aFigureGivenAsTextIsReadAsANumber() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":"200","remaining":"125","percent_remaining":"62.5"}"#))))
        let window = try #require(reading.windows.first)
        #expect(window.usedFraction == 0.375)
        #expect(window.note == "125 of 200 left")
    }

    @Test func aFigureThatIsNotANumberCountsAsMissing() throws {
        // The percentage is not a number, so the remainder over the entitlement decides: 125 of 200 used 37.5%.
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200,"remaining":125,"percent_remaining":"lots"}"#))))
        let window = try #require(reading.windows.first)
        #expect(window.usedFraction == 0.375)
        #expect(window.reading == .current)
    }

    @Test func thePercentageLeftIsComputedFromTheRemainderWhenItIsMissing() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200,"remaining":125}"#))))
        let window = try #require(reading.windows.first)
        #expect(window.usedFraction == 0.375)
    }

    @Test func theShareUsedIsOneMinusThePercentageLeft() throws {
        let reading = try map(document(snapshots(("premium_interactions", limitedPremium), ("chat", limitedChat))))
        let premium = try #require(reading.windows.first)
        // 70% left is 30% used; the subtraction is in binary floating point, so the comparison allows for rounding.
        #expect(abs(premium.usedFraction - 0.3) < 1e-9)
        #expect(reading.windows.last?.usedFraction == 0.375)
    }

    @Test func aPercentageAboveOneHundredLeavesNothingUsed() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200,"percent_remaining":150}"#))))
        #expect(reading.windows.first?.usedFraction == 0)
    }

    @Test func aNegativePercentageMeansEverythingUsed() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200,"percent_remaining":-5}"#))))
        #expect(reading.windows.first?.usedFraction == 1)
    }

    @Test func aNegativeRemainderReadsAsNothingLeft() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200,"remaining":-10}"#))))
        let window = try #require(reading.windows.first)
        #expect(window.usedFraction == 1)
        #expect(window.note == "0 of 200 left")
    }

    @Test func aFractionalRemainderIsRoundedToTheNearestWholeNumber() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200,"remaining":124.6}"#))))
        #expect(reading.windows.first?.note == "125 of 200 left")
    }

    @Test func aNoteNeedsTheRemainder() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":200,"percent_remaining":62.5}"#))))
        let window = try #require(reading.windows.first)
        #expect(window.usedFraction == 0.375)
        #expect(window.note == nil)
    }

    @Test func theNoteGivesTheRemainderAndTheEntitlement() throws {
        let reading = try map(document(snapshots(("chat", limitedChat))))
        #expect(reading.windows.first?.note == "125 of 200 left")
    }

    @Test func aLargeFigureIsWrittenWithoutGrouping() throws {
        let reading = try map(document(snapshots(("chat", #"{"entitlement":1000000,"remaining":999999}"#))))
        #expect(reading.windows.first?.note == "999999 of 1000000 left")
    }

    // MARK: Order, titles and identity

    @Test func theKnownAllowancesKeepTheirFixedOrderWhateverTheInputOrder() throws {
        let reading = try map(document(snapshots(
            ("completions", limitedCompletions),
            ("chat", limitedChat),
            ("premium_interactions", limitedPremium)
        )))
        #expect(reading.windows.map(\.id) == ["premium_interactions", "chat", "completions"])
        #expect(reading.windows.map(\.title) == ["Premium requests", "Chat messages", "Completions"])
    }

    @Test func theAllowancesThisBuildDoesNotKnowAreSortedByKey() throws {
        let reading = try map(document(snapshots(("zeta_x", limitedChat), ("alpha_y", limitedChat), ("chat", limitedChat))))
        #expect(reading.windows.map(\.id) == ["chat", "alpha_y", "zeta_x"])
    }

    @Test func anAllowanceThisBuildDoesNotKnowFollowsTheKnownOnesUnderATitleFromItsKey() throws {
        let reading = try map(document(snapshots(("code_review", limitedChat), ("chat", limitedChat))))
        #expect(reading.windows.map(\.title) == ["Chat messages", "Code Review"])
        #expect(reading.windows.allSatisfy { $0.kind == .monthly })
    }

    @Test func aKeyWithoutLettersGetsTheUnnamedTitle() throws {
        let reading = try map(document(snapshots(("2026", limitedChat))))
        #expect(reading.windows.map(\.title) == ["Unnamed allowance"])
    }

    @Test func fieldsThisBuildDoesNotKnowAreIgnored() throws {
        let plain = try map(document(snapshots(("chat", limitedChat))))
        let withUnknown = limitedChat.dropLast() + #","future_field":{"anything":[1,2,3]}}"#
        let extra = try map(document(snapshots(("chat", String(withUnknown)))))
        #expect(extra.windows == plain.windows)
    }

    // MARK: Plan and login

    @Test func aFreeSignInIsNamedWithFreeAfterThePlan() throws {
        let reading = try map(#"{"copilot_plan":"individual","access_type_sku":"free_limited_copilot","quota_snapshots":{}}"#)
        #expect(reading.planName == "Individual Free")
    }

    @Test func aFreeSignInWithoutAPlanIsFree() throws {
        let reading = try map(#"{"access_type_sku":"free_limited_copilot","quota_snapshots":{}}"#)
        #expect(reading.planName == "Free")
    }

    @Test func aPaidSignInHasNoFreeSuffix() throws {
        let reading = try map(#"{"copilot_plan":"individual","access_type_sku":"plus_monthly_subscriber_quota","quota_snapshots":{}}"#)
        #expect(reading.planName == "Individual")
    }

    @Test func aSignInWithoutAPlanOrAFreeSKUHasNoPlan() throws {
        let reading = try map(#"{"access_type_sku":"business_seat","quota_snapshots":{}}"#)
        #expect(reading.planName == nil)
    }

    @Test func aBlankPlanIsNoPlan() throws {
        let reading = try map(#"{"copilot_plan":"   ","access_type_sku":"business_seat","quota_snapshots":{}}"#)
        #expect(reading.planName == nil)
    }

    @Test func underscoresInThePlanBecomeSpaces() throws {
        let reading = try map(#"{"copilot_plan":"business_plus","quota_snapshots":{}}"#)
        #expect(reading.planName == "Business plus")
    }

    @Test func theLoginIsTheAccountLabel() throws {
        let reading = try map(document(snapshots(("chat", limitedChat))))
        #expect(reading.accountLabel == "octo-example")
        #expect(reading.source == .liveAPI)
        #expect(reading.dataAsOf == nil)
    }

    @Test func aBlankLoginHasNoAccountLabel() throws {
        let reading = try map(#"{"login":"  ","quota_snapshots":{}}"#)
        #expect(reading.accountLabel == nil)
    }

    // MARK: Renewal

    /// A document with one limited chat allowance and the given renewal members, which are JSON members without a comma at the end.
    private func withRenewal(_ members: String) -> String {
        #"{"quota_snapshots":{"chat":\#(limitedChat)},\#(members)}"#
    }

    @Test func theUTCRenewalIsUsedWhenGiven() throws {
        let reading = try map(withRenewal(#""quota_reset_date":"2026-12-01","quota_reset_date_utc":"2026-11-01T00:00:00.000Z""#))
        #expect(reading.windows.first?.resetsAt == utc(2026, 11, 1))
    }

    @Test func theDayFallsBackToMidnightUTC() throws {
        let reading = try map(withRenewal(#""quota_reset_date":"2026-11-01""#))
        #expect(reading.windows.first?.resetsAt == utc(2026, 11, 1))
    }

    @Test func aFallbackThatCarriesATimeIsReadAsWritten() throws {
        let reading = try map(withRenewal(#""quota_reset_date":"2026-11-01T10:30:00Z""#))
        #expect(reading.windows.first?.resetsAt == utc(2026, 11, 1).addingTimeInterval(10 * 3_600 + 30 * 60))
    }

    @Test func aRenewalInMillisecondsIsRead() throws {
        let reading = try map(withRenewal(#""quota_reset_date_utc":1793491200000"#))
        #expect(reading.windows.first?.resetsAt == utc(2026, 11, 1))
    }

    @Test func aMissingRenewalLeavesTheResetAndTheMonthUnknown() throws {
        let reading = try map(#"{"quota_snapshots":{"chat":\#(limitedChat)}}"#)
        let window = try #require(reading.windows.first)
        #expect(window.resetsAt == nil)
        #expect(window.duration == nil)
    }

    @Test func aMalformedRenewalIsUnknown() throws {
        let reading = try map(withRenewal(#""quota_reset_date_utc":"soon""#))
        let window = try #require(reading.windows.first)
        #expect(window.resetsAt == nil)
        #expect(window.duration == nil)
    }

    @Test func aDayThatDoesNotExistIsNoRenewalAndIsNotCarriedIntoTheNextMonth() throws {
        // 30 February is not 2 March: the service never named that renewal, so the window keeps no reset.
        let reading = try map(withRenewal(#""quota_reset_date":"2026-02-30""#))
        let window = try #require(reading.windows.first)
        #expect(window.resetsAt == nil)
        #expect(window.duration == nil)
    }

    @Test func aDayAfterTheLastDayOfAShortMonthIsNoRenewal() throws {
        let reading = try map(withRenewal(#""quota_reset_date":"2026-04-31""#))
        #expect(reading.windows.first?.resetsAt == nil)
    }

    @Test func aLeapDayIsARenewal() throws {
        let reading = try map(withRenewal(#""quota_reset_date":"2028-02-29""#))
        #expect(reading.windows.first?.resetsAt == utc(2028, 2, 29))
    }

    @Test func anImpossibleUTCRenewalFallsBackToTheDay() throws {
        let reading = try map(withRenewal(#""quota_reset_date_utc":"2026-02-30T00:00:00.000Z","quota_reset_date":"2026-11-01""#))
        #expect(reading.windows.first?.resetsAt == utc(2026, 11, 1))
    }

    // The expected lengths are typed as TimeInterval: an integer product in the assertion is read as an Int and never equals the Double.

    @Test func aMonthOfThirtyDaysIsItsLength() throws {
        let reading = try map(withRenewal(#""quota_reset_date_utc":"2026-10-01T00:00:00.000Z""#))
        let thirtyDays: TimeInterval = 30 * 86_400
        #expect(reading.windows.first?.duration == thirtyDays)
    }

    @Test func aMonthOfThirtyOneDaysIsItsLength() throws {
        let reading = try map(withRenewal(#""quota_reset_date_utc":"2026-11-01T00:00:00.000Z""#))
        let thirtyOneDays: TimeInterval = 31 * 86_400
        #expect(reading.windows.first?.duration == thirtyOneDays)
    }

    @Test func februaryHasTwentyEightDaysInAnOrdinaryYear() throws {
        let reading = try map(withRenewal(#""quota_reset_date_utc":"2027-03-01T00:00:00.000Z""#))
        let twentyEightDays: TimeInterval = 28 * 86_400
        #expect(reading.windows.first?.duration == twentyEightDays)
    }

    @Test func februaryHasTwentyNineDaysInALeapYear() throws {
        let reading = try map(withRenewal(#""quota_reset_date_utc":"2028-03-01T00:00:00.000Z""#))
        let twentyNineDays: TimeInterval = 29 * 86_400
        #expect(reading.windows.first?.duration == twentyNineDays)
    }
}
