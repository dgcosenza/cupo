import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Billing documents of unexpected shape. Each gives the reading that the rest of the document supports, or the
/// specified error. None of them may trap.
@Suite struct GrokBuildRobustnessTests {
    private let unreadable = ProviderError.invalidResponse("Grok Build sent a response Cupo could not read.")
    private let noCredit = ProviderError.unavailable("Grok reported no credit usage for this account.")

    /// The reading, or the error, that mapping one billing document gives.
    private func outcome(_ document: String) throws -> Result<ProviderReading, ProviderError> {
        let root = try JSONValue.parse(document)
        do {
            return .success(try GrokBuildUsageMapper.reading(from: root, planName: nil, accountLabel: nil))
        } catch let error as ProviderError {
            return .failure(error)
        }
    }

    @Test func damagedDetailsAroundAGoodCreditFigureKeepTheWindowAndGiveNoFacts() throws {
        let documents = [
            #"{"config":{"creditUsagePercent":47,"currentPeriod":"weekly","productUsage":null,"isUnifiedBillingUser":null}}"#,
            #"{"config":{"creditUsagePercent":47,"productUsage":[null,42,"x",{"product":null,"usagePercent":5}],"isUnifiedBillingUser":"yes"}}"#,
            #"{"config":{"creditUsagePercent":47,"currentPeriod":{"type":123,"start":true,"end":[]},"billingPeriodEnd":null}}"#,
            #"{"config":{"creditUsagePercent":47,"productUsage":{},"currentPeriod":{"type":null}}}"#,
        ]
        for document in documents {
            let reading = try outcome(document).get()
            #expect(reading.windows.count == 1, "\(document)")
            let window = try #require(reading.windows.first)
            #expect(window.id == "period", "\(document)")
            #expect(window.kind == .custom, "\(document)")
            #expect(window.title == "Billing period", "\(document)")
            #expect(window.usedFraction == 0.47, "\(document)")
            #expect(window.resetsAt == nil, "\(document)")
            #expect(window.duration == nil, "\(document)")
            #expect(reading.facts.isEmpty, "\(document)")
        }
    }

    @Test func aCreditFigureOfTheWrongShapeIsUnreadable() throws {
        let documents = [
            #"{"config":{"creditUsagePercent":[47]}}"#,
            #"{"config":{"creditUsagePercent":{"value":47}}}"#,
            #"{"config":{"creditUsagePercent":true}}"#,
        ]
        for document in documents {
            let result = try outcome(document)
            #expect(result == .failure(unreadable), "\(document)")
        }
    }

    @Test func anAbsentOrNullCreditFigureIsUnavailableWhateverElseTheDocumentHolds() throws {
        let documents = [
            #"{"config":{"productUsage":[{"product":"GrokBuild","usagePercent":40}],"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY"}}}"#,
            #"{"config":{"creditUsagePercent":null,"productUsage":[{"product":"GrokBuild","usagePercent":40}]}}"#,
        ]
        for document in documents {
            let result = try outcome(document)
            #expect(result == .failure(noCredit), "\(document)")
        }
    }

    @Test func aFigureAndAPeriodFarOutsideTheUsualRangeAreReadWithoutTrapping() throws {
        // 1e300 as a period end is read as milliseconds, which puts it far in the future. The window keeps its usage and type.
        let document = #"{"config":{"creditUsagePercent":-1e308,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-10-06T21:42:39Z","end":1e300}}}"#
        let reading = try outcome(document).get()
        let window = try #require(reading.windows.first)
        #expect(window.kind == .weekly)
        #expect(window.id == "weekly")
        #expect(window.usedFraction == 0)
    }
}
