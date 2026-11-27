import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

@Suite struct DeepSeekProviderTests {
    @Test func detectFindsKeychainItem() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "DeepSeek", secret: "FAKE-DEEPSEEK-KEY")
        let provider = DeepSeekProvider()
        let result = await provider.detect(in: parts.environment)
        #expect(result.isDetected)
    }

    @Test func fetchMapsBalance() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "DeepSeek", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"42.50","granted_balance":"2.50","topped_up_balance":"40.00"}]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.isEmpty)
        #expect(reading.facts.count == 3)
    }

    @Test func unavailableBalanceThrows() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "DeepSeek", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":false,"balance_infos":[]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error.message.contains("unavailable") || error.message.contains("balance"))
        } catch {
            Issue.record("Unexpected error: \\(error)")
        }
    }
}
