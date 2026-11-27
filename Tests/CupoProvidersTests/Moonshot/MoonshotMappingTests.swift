import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// Mapping of the Moonshot balance response.
@Suite struct MoonshotMappingTests {
    private let unreadable = ProviderError.invalidResponse("Moonshot sent a response Cupo could not read.")

    private func map(_ json: String) throws -> ProviderReading {
        try MoonshotUsageMapper.reading(fromBody: Data(json.utf8))
    }

    private func failure(_ json: String) -> ProviderError? {
        do { _ = try map(json); return nil } catch { return error as? ProviderError }
    }

    @Test func theBalanceFixtureProducesFactsAndNoAttentionWindow() throws {
        let reading = try map(MoonshotFixtures.balance)
        #expect(reading.source == .liveAPI)
        #expect(reading.windows.isEmpty)
        #expect(reading.facts == [
            UsageFact(label: "Available balance", value: "12.34"),
            UsageFact(label: "Voucher balance", value: "5.00"),
            UsageFact(label: "Cash balance", value: "7.34"),
        ])
    }

    @Test func aNonPositiveAvailableBalanceProducesAttention() throws {
        let reading = try map(MoonshotFixtures.depleted)
        #expect(reading.facts.contains(UsageFact(label: "Available balance", value: "0.00")))
        let window = try #require(reading.windows.first)
        #expect(window.id == "balance")
        #expect(window.kind == .custom)
        #expect(window.title == "Balance")
        #expect(window.usedFraction == 1)
        #expect(window.note == "The available balance is not positive.")
    }

    @Test func missingDataIsUnreadable() {
        #expect(failure(#"{"status":true}"#) == unreadable)
    }

    @Test func nonObjectBodyIsUnreadable() {
        #expect(failure("[]") == unreadable)
    }

    @Test func missingBalanceFieldsIsUnreadable() {
        #expect(failure(#"{"data":{}}"#) == unreadable)
    }

    @Test func aSingleBalanceFieldIsEnough() throws {
        let reading = try map(#"{"data":{"available_balance":3}}"#)
        #expect(reading.facts == [UsageFact(label: "Available balance", value: "3.00")])
        #expect(reading.windows.isEmpty)
    }
}
