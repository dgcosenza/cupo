import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The mapping of a Grok Bot cache entry to a reading. These tests build the content in memory and read no file.
@Suite struct GrokBotUsageMappingTests {
    private let unreadable = ProviderError.invalidResponse("Grok Bot’s usage cache could not be read.")
    private let noReading = ProviderError.unavailable("Grok Bot has not recorded a usage reading yet. Open Grok Bot once.")

    @Test func fixtureMapsToTheExpectedReading() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.weeklyUsage))
        #expect(reading == GrokBotFixtures.expectedReading)
    }

    @Test func fixtureWindowCarriesEveryMappedValue() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.weeklyUsage))
        #expect(reading.windows.count == 1)
        let window = try #require(reading.windows.first)
        #expect(window.id == "weekly")
        #expect(window.kind == .weekly)
        #expect(window.title == "Weekly")
        #expect(window.group == nil)
        #expect(window.usedFraction == 1)
        #expect(window.resetsAt == GrokBotFixtures.resetAt)
        #expect(window.duration == 604_800)
        #expect(window.isDisabled == false)
        #expect(window.note == nil)
    }

    @Test func fixtureReadingCarriesPlanTimeSourceAndNoFacts() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.weeklyUsage))
        #expect(reading.planName == "SuperGrok")
        #expect(reading.accountLabel == nil)
        #expect(reading.facts.isEmpty)
        #expect(reading.source == .localCache)
        #expect(reading.dataAsOf == GrokBotFixtures.readAt)
    }

    @Test func percentUsedBecomesAFraction() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":42.5,"nextResetMs":1792025372304}"#
        )))
        #expect(reading.windows.first?.usedFraction == 0.425)
    }

    @Test func percentUsedGivenAsTextIsRead() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":"42","nextResetMs":1792025372304}"#
        )))
        #expect(reading.windows.first?.usedFraction == 0.42)
    }

    @Test func percentUsedAboveOneHundredIsClampedToOne() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":250,"nextResetMs":1792025372304}"#
        )))
        #expect(reading.windows.first?.usedFraction == 1)
    }

    @Test func percentUsedBelowZeroIsClampedToZero() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":-10,"nextResetMs":1792025372304}"#
        )))
        #expect(reading.windows.first?.usedFraction == 0)
    }

    @Test func unusedWindowWithoutResetHasNoNote() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":0,"nextResetMs":null}"#
        )))
        let window = try #require(reading.windows.first)
        #expect(window.usedFraction == 0)
        #expect(window.resetsAt == nil)
        #expect(window.note == nil)
    }

    @Test func nullResetTimeLeavesTheWindowWithoutAResetTime() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"nextResetMs":null,"grokPlanLabel":"SuperGrok"}"#
        )))
        let window = try #require(reading.windows.first)
        #expect(window.id == "weekly")
        #expect(window.kind == .weekly)
        #expect(window.usedFraction == 0.3)
        #expect(window.resetsAt == nil)
        #expect(window.duration == 604_800)
        #expect(window.note == nil)
    }

    @Test func missingResetTimeLeavesTheWindowWithoutAResetTime() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":30}"#
        )))
        #expect(reading.windows.first?.resetsAt == nil)
    }

    @Test func resetTimeGivenAsIsoTextIsRead() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"nextResetMs":"2026-10-15T00:49:32Z"}"#
        )))
        let resetsAt = try #require(reading.windows.first?.resetsAt)
        #expect(abs(resetsAt.timeIntervalSince1970 - 1_792_025_372) < 0.001)
    }

    @Test func resetTimeGivenAsNumericTextIsRead() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"nextResetMs":"1792025372304"}"#
        )))
        #expect(reading.windows.first?.resetsAt == GrokBotFixtures.resetAt)
    }

    @Test func resetTimeInThePastIsReportedAsWritten() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":60,"nextResetMs":1791000000000}"#
        )))
        let window = try #require(reading.windows.first)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_791_000_000))
        #expect(window.usedFraction == 0.6)
        #expect(window.note == nil)
    }

    @Test func missingPlanLabelIsNil() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"nextResetMs":1792025372304}"#
        )))
        #expect(reading.planName == nil)
    }

    @Test func blankPlanLabelIsNil() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"grokPlanLabel":"   "}"#
        )))
        #expect(reading.planName == nil)
    }

    @Test func planLabelIsTrimmed() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"grokPlanLabel":"  SuperGrok  "}"#
        )))
        #expect(reading.planName == "SuperGrok")
    }

    @Test func missingReadTimeIsNil() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"nextResetMs":1792025372304}"#,
            readAtMs: nil
        )))
        #expect(reading.dataAsOf == nil)
    }

    @Test func readTimeGivenAsIsoTextIsRead() throws {
        let reading = try GrokBotUsageMapper.reading(from: data(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"nextResetMs":1792025372304}"#,
            readAtMs: #""2026-10-11T15:48:42.808Z""#
        )))
        let dataAsOf = try #require(reading.dataAsOf)
        #expect(abs(dataAsOf.timeIntervalSince1970 - GrokBotFixtures.readAt.timeIntervalSince1970) < 0.001)
    }

    @Test func kindOtherThanPresentIsNoReadingYet() {
        for kind in ["absent", "signedOut", "PRESENT", ""] {
            let error = mappingError(data(#"{"schemaVersion":2,"value":{"kind":"\#(kind)"}}"#))
            let providerError = error as? ProviderError
            #expect(providerError == noReading)
        }
    }

    @Test func missingKindIsNoReadingYet() {
        let error = mappingError(data(#"{"value":{"reading":{"usage":{"percentUsed":5}}}}"#))
        #expect((error as? ProviderError) == noReading)
    }

    @Test func missingValueIsNoReadingYet() {
        let error = mappingError(data(#"{"schemaVersion":2}"#))
        #expect((error as? ProviderError) == noReading)
    }

    @Test func valueThatIsNotAnObjectIsNoReadingYet() {
        let error = mappingError(data(#"{"value":"present"}"#))
        #expect((error as? ProviderError) == noReading)
    }

    @Test func topLevelArrayIsNoReadingYet() {
        let error = mappingError(data(#"[{"value":{"kind":"present"}}]"#))
        #expect((error as? ProviderError) == noReading)
    }

    @Test func presentKindWithoutReadingIsUnreadable() {
        let error = mappingError(data(#"{"value":{"kind":"present"}}"#))
        #expect((error as? ProviderError) == unreadable)
    }

    @Test func missingPercentUsedIsUnreadable() {
        let error = mappingError(data(GrokBotFixtures.document(
            usage: #"{"nextResetMs":1792025372304,"grokPlanLabel":"SuperGrok"}"#
        )))
        #expect((error as? ProviderError) == unreadable)
    }

    @Test func nullPercentUsedIsUnreadable() {
        let error = mappingError(data(GrokBotFixtures.document(usage: #"{"percentUsed":null}"#)))
        #expect((error as? ProviderError) == unreadable)
    }

    @Test func percentUsedThatIsNotANumberIsUnreadable() {
        let error = mappingError(data(GrokBotFixtures.document(usage: #"{"percentUsed":"lots"}"#)))
        #expect((error as? ProviderError) == unreadable)
    }

    @Test func nonFinitePercentUsedIsUnreadable() {
        let error = mappingError(data(GrokBotFixtures.document(usage: #"{"percentUsed":1e400}"#)))
        #expect((error as? ProviderError) == unreadable)
    }

    @Test func truncatedJSONIsUnreadable() {
        let error = mappingError(data(#"{"value":{"kind":"present""#))
        #expect((error as? ProviderError) == unreadable)
    }

    @Test func trailingTextAfterTheDocumentIsUnreadable() {
        let error = mappingError(data(GrokBotFixtures.weeklyUsage + " trailing"))
        #expect((error as? ProviderError) == unreadable)
    }

    @Test func emptyContentIsUnreadable() {
        let error = mappingError(Data())
        #expect((error as? ProviderError) == unreadable)
    }

    private func data(_ text: String) -> Data {
        Data(text.utf8)
    }

    /// The error that mapping `bytes` throws, or `nil` when the mapping returns a reading.
    private func mappingError(_ bytes: Data) -> Error? {
        do {
            _ = try GrokBotUsageMapper.reading(from: bytes)
            return nil
        } catch {
            return error
        }
    }
}
