import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The facts of a billing document: the product shares, the billing fact and the text they show.
@Suite struct GrokBuildFactsTests {
    /// The facts that are derived from a `config` object written as JSON text. The credit figure is not needed for them.
    private func facts(_ config: String) throws -> [UsageFact] {
        let json = try JSONValue.parse(config)
        return GrokBuildProductUsage.facts(from: json)
    }

    private let sharedBilling = UsageFact(label: "Billing", value: "Shared with your other Grok products")

    // MARK: The fixtures

    @Test func fullFixtureListsTheTwoProductsWithAShareAndTheSharedBilling() throws {
        let root = try JSONValue.parse(GrokBuildFixtures.billing)
        let reading = try GrokBuildUsageMapper.reading(from: root, planName: nil, accountLabel: nil)
        #expect(reading.facts == [
            UsageFact(label: "Usage by product", value: "Grok Build 98% · Grok Tasks 2%"),
            sharedBilling,
        ])
    }

    @Test func partialFixtureListsOnlyTheProductWithAShare() throws {
        let root = try JSONValue.parse(GrokBuildFixtures.billingPartial)
        let reading = try GrokBuildUsageMapper.reading(from: root, planName: nil, accountLabel: nil)
        #expect(reading.facts == [
            UsageFact(label: "Usage by product", value: "Grok Build 100%"),
            sharedBilling,
        ])
    }

    // MARK: Which products appear

    @Test func aProductWithAZeroShareIsLeftOut() throws {
        let f = try facts(#"{"productUsage":[{"product":"GrokBuild","usagePercent":0},{"product":"GrokTasks","usagePercent":5}]}"#)
        #expect(f == [UsageFact(label: "Usage by product", value: "Grok Tasks 5%")])
    }

    @Test func aProductWithoutAShareIsLeftOut() throws {
        let f = try facts(#"{"productUsage":[{"product":"GrokChat"},{"product":"GrokTasks","usagePercent":5}]}"#)
        #expect(f == [UsageFact(label: "Usage by product", value: "Grok Tasks 5%")])
    }

    @Test func aProductWithANonNumericShareIsLeftOut() throws {
        let f = try facts(#"{"productUsage":[{"product":"GrokChat","usagePercent":"lots"},{"product":"GrokTasks","usagePercent":5}]}"#)
        #expect(f == [UsageFact(label: "Usage by product", value: "Grok Tasks 5%")])
    }

    @Test func aProductWithoutANameIsLeftOut() throws {
        let f = try facts(#"{"productUsage":[{"usagePercent":40},{"product":"  ","usagePercent":30},{"product":"GrokTasks","usagePercent":5}]}"#)
        #expect(f == [UsageFact(label: "Usage by product", value: "Grok Tasks 5%")])
    }

    @Test func aNumericStringShareIsAccepted() throws {
        let f = try facts(#"{"productUsage":[{"product":"GrokX","usagePercent":"7"}]}"#)
        #expect(f == [UsageFact(label: "Usage by product", value: "Grok X 7%")])
    }

    @Test func noPositiveShareMeansNoUsageFact() throws {
        let f = try facts(#"{"productUsage":[{"product":"GrokBuild","usagePercent":0},{"product":"GrokChat"}]}"#)
        #expect(f.isEmpty)
    }

    @Test func aMissingProductListMeansNoUsageFact() throws {
        let f = try facts("{}")
        #expect(f.isEmpty)
    }

    @Test func aProductListThatIsNotAnArrayMeansNoUsageFact() throws {
        let f = try facts(#"{"productUsage":{"product":"GrokBuild","usagePercent":5}}"#)
        #expect(f.isEmpty)
    }

    @Test func aNullOrEmptyProductListMeansNoUsageFact() throws {
        let nullList = try facts(#"{"productUsage":null}"#)
        let emptyList = try facts(#"{"productUsage":[]}"#)
        #expect(nullList.isEmpty)
        #expect(emptyList.isEmpty)
    }

    @Test func aShareOutsideTheRangeOfADoubleIsClampedOrLeftOut() throws {
        // 1e308 is a finite share above the whole, so it reads as 100%. 1e400 overflows to infinity, which is no share.
        let f = try facts(#"{"productUsage":[{"product":"GrokBuild","usagePercent":1e400},{"product":"GrokTasks","usagePercent":1e308}]}"#)
        #expect(f == [UsageFact(label: "Usage by product", value: "Grok Tasks 100%")])
    }

    // MARK: Order

    @Test func productsAreListedHighestShareFirst() throws {
        let f = try facts(#"{"productUsage":[{"product":"GrokTasks","usagePercent":2},{"product":"GrokBuild","usagePercent":98}]}"#)
        #expect(f == [UsageFact(label: "Usage by product", value: "Grok Build 98% · Grok Tasks 2%")])
    }

    @Test func equalSharesKeepTheOrderTheServiceSentThem() throws {
        let f = try facts(#"{"productUsage":[{"product":"GrokChat","usagePercent":10},{"product":"GrokBuild","usagePercent":10}]}"#)
        #expect(f == [UsageFact(label: "Usage by product", value: "Grok Chat 10% · Grok Build 10%")])
    }

    // MARK: Percentages

    @Test func aShareIsShownWithoutDecimals() {
        #expect(GrokBuildProductUsage.percentText(98.6) == "99%")
        #expect(GrokBuildProductUsage.percentText(98.4) == "98%")
        #expect(GrokBuildProductUsage.percentText(100) == "100%")
    }

    @Test func aHalfPercentRoundsUp() {
        #expect(GrokBuildProductUsage.percentText(0.5) == "1%")
    }

    @Test func aPositiveShareBelowOneIsShownAsLessThanOne() {
        #expect(GrokBuildProductUsage.percentText(0.4) == "<1%")
        #expect(GrokBuildProductUsage.percentText(0.001) == "<1%")
    }

    @Test func anExactZeroIsShownAsZero() {
        #expect(GrokBuildProductUsage.percentText(0) == "0%")
    }

    @Test func aShareAboveTheWholeIsShownAsOneHundred() throws {
        let f = try facts(#"{"productUsage":[{"product":"GrokBuild","usagePercent":150}]}"#)
        #expect(f == [UsageFact(label: "Usage by product", value: "Grok Build 100%")])
    }

    // MARK: Product names

    @Test func aCamelCaseProductNameIsSplitAtItsCapitals() {
        #expect(GrokBuildProductUsage.displayName("GrokBuild") == "Grok Build")
        #expect(GrokBuildProductUsage.displayName("GrokTasks") == "Grok Tasks")
        #expect(GrokBuildProductUsage.displayName("GrokImagine") == "Grok Imagine")
    }

    @Test func aRunOfCapitalsStaysTogetherUntilTheNextWord() {
        #expect(GrokBuildProductUsage.displayName("CLIBuild") == "CLI Build")
        #expect(GrokBuildProductUsage.displayName("GrokCLI") == "Grok CLI")
        #expect(GrokBuildProductUsage.displayName("XAI") == "XAI")
    }

    @Test func aDigitBeforeACapitalStartsAWord() {
        #expect(GrokBuildProductUsage.displayName("Grok4Build") == "Grok4 Build")
    }

    @Test func aNameThatAlreadyHasSpacesOrSeparatorsIsUnchanged() {
        #expect(GrokBuildProductUsage.displayName("Grok Build") == "Grok Build")
        #expect(GrokBuildProductUsage.displayName("grok_build") == "grok_build")
    }

    @Test func aLowerCaseFirstLetterIsKept() {
        #expect(GrokBuildProductUsage.displayName("grokBuild") == "grok Build")
    }

    // MARK: Billing

    @Test func unifiedBillingAddsTheSharedBillingFact() throws {
        let f = try facts(#"{"isUnifiedBillingUser":true}"#)
        #expect(f == [sharedBilling])
    }

    @Test func separateBillingAddsNoFact() throws {
        let f = try facts(#"{"isUnifiedBillingUser":false}"#)
        #expect(f.isEmpty)
    }

    @Test func aBillingFlagThatIsNotABooleanAddsNoFact() throws {
        let asText = try facts(#"{"isUnifiedBillingUser":"true"}"#)
        let asNumber = try facts(#"{"isUnifiedBillingUser":1}"#)
        #expect(asText.isEmpty)
        #expect(asNumber.isEmpty)
    }

    @Test func theUsageFactComesBeforeTheBillingFact() throws {
        let f = try facts(#"{"productUsage":[{"product":"GrokBuild","usagePercent":40}],"isUnifiedBillingUser":true}"#)
        #expect(f.map(\.label) == ["Usage by product", "Billing"])
    }
}
