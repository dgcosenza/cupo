import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

@Suite struct OpenRouterProviderTests {
    @Test func detectFindsKeychainItem() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "OpenRouter", secret: "FAKE-OPENROUTER-KEY")
        let provider = OpenRouterProvider()
        let result = await provider.detect(in: parts.environment)
        #expect(result.isDetected)
    }

    @Test func fetchMapsKeyAndCredit() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "OpenRouter", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k","limit":50,"limit_remaining":32.5,"limit_reset":"monthly","usage":17.5,"usage_daily":2.5,"usage_weekly":6.25,"usage_monthly":17.5,"is_free_tier":false}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":100,"total_usage":40}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.count == 1)
        #expect(reading.windows.first?.id == "key-limit")
        #expect(reading.facts.count >= 1)
    }

    @Test func missingKeyNeedsSetup() async {
        let parts = TestEnvironment.make()
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error.message.contains("key"))
        } catch {
            Issue.record("Unexpected error: \\(error)")
        }
    }
}
