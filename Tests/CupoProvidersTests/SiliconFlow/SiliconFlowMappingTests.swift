import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// Mapping of the SiliconFlow user-info response.
@Suite struct SiliconFlowMappingTests {
    private let unreadable = ProviderError.invalidResponse("SiliconFlow sent a response Cupo could not read.")

    private func map(_ json: String) throws -> ProviderReading {
        try SiliconFlowUsageMapper.reading(fromBody: Data(json.utf8))
    }

    private func failure(_ json: String) -> ProviderError? {
        do { _ = try map(json); return nil } catch { return error as? ProviderError }
    }

    @Test func theUserInfoFixtureProducesFactsAndNoAttentionWindow() throws {
        let reading = try map(SiliconFlowFixtures.userInfo)
        #expect(reading.source == .liveAPI)
        #expect(reading.windows.isEmpty)
        #expect(reading.facts == [
            UsageFact(label: "Balance", value: "8.50"),
            UsageFact(label: "Charge balance", value: "10.00"),
            UsageFact(label: "Total balance", value: "18.50"),
            UsageFact(label: "Status", value: "normal"),
        ])
    }

    @Test func anAbnormalStatusProducesAttention() throws {
        let reading = try map(SiliconFlowFixtures.abnormalStatus)
        #expect(reading.facts.contains(UsageFact(label: "Status", value: "suspended")))
        let window = try #require(reading.windows.first)
        #expect(window.id == "account_status")
        #expect(window.kind == .custom)
        #expect(window.title == "Account status")
        #expect(window.usedFraction == 1)
        #expect(window.note == "The account status is not normal.")
    }

    @Test func missingDataIsUnreadable() {
        #expect(failure(#"{"status":true}"#) == unreadable)
    }

    @Test func nonObjectBodyIsUnreadable() {
        #expect(failure("[]") == unreadable)
    }

    @Test func missingExpectedFieldsIsUnreadable() {
        #expect(failure(#"{"data":{}}"#) == unreadable)
    }

    @Test func statusAloneIsEnough() throws {
        let reading = try map(#"{"data":{"status":"normal"}}"#)
        #expect(reading.facts == [UsageFact(label: "Status", value: "normal")])
        #expect(reading.windows.isEmpty)
    }
}
