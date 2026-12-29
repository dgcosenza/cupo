import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

@Suite struct OpenRouterProviderTests {
    @Test func detectFindsKeychainItem() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        let provider = OpenRouterProvider()
        let result = await provider.detect(in: parts.environment)
        #expect(result.isDetected)
    }

    @Test func fetchMapsKeyAndCredit() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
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
        #expect(reading.windows.first?.usedFraction == 0.35)
        #expect(reading.facts.count == 4)
        #expect(reading.accountLabel == "k")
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
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func missingFieldsProduceNoWindow() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k"}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.isEmpty)
        #expect(reading.facts.isEmpty)
    }

    @Test func malformedJSONThrows() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: "not json")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .invalidResponse("OpenRouter sent a response Cupo could not read."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func bodyWithoutDataThrows() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"foo":1}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .invalidResponse("OpenRouter sent a response Cupo could not read."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func status401ThrowsNeedsAuthentication() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 401, json: "{}")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .needsAuthentication("OpenRouter rejected this API key. Check the key and try again."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func status403ThrowsUnavailable() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 403, json: "{}")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .unavailable("This OpenRouter account has no usage to report."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func status429WithRetryAfter() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 429, json: "{}", headers: ["retry-after": "10"])
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .rateLimited(retryAfter: 10))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func status429WithoutRetryAfter() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 429, json: "{}")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .rateLimited(retryAfter: nil))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func status500ThrowsNetwork() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 500, json: "{}")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error.message.contains("unavailable") || error.message.contains("OpenRouter"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func status503ThrowsNetwork() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 503, json: "{}")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error.message.contains("unavailable") || error.message.contains("OpenRouter"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func unexpectedStatusThrows() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 418, json: "{}")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .invalidResponse("OpenRouter answered with an unexpected status (HTTP 418)."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func creditsFailingStillReads() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k","limit":50,"limit_remaining":32.5,"limit_reset":"monthly","usage":17.5,"usage_monthly":17.5}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 500, json: "{}")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.count == 1)
        #expect(!reading.facts.contains(where: { $0.label == "Balance" }))
    }

    @Test func creditsMissingFieldsNoBalanceFact() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k","limit":50,"limit_remaining":32.5,"limit_reset":"monthly","usage":17.5,"usage_monthly":17.5}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":100}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(!reading.facts.contains(where: { $0.label == "Balance" }))
    }

    @Test func creditsUnreadableNoBalanceFact() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k","limit":50,"limit_remaining":32.5,"limit_reset":"monthly","usage":17.5,"usage_monthly":17.5}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: "not json")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(!reading.facts.contains(where: { $0.label == "Balance" }))
    }

    @Test func credits401NoBalanceFact() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k","limit":50,"limit_remaining":32.5,"limit_reset":"monthly","usage":17.5,"usage_monthly":17.5}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 401, json: "{}")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.count == 1)
        #expect(!reading.facts.contains(where: { $0.label == "Balance" }))
    }

    @Test func limitResetDaily() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":10,"limit_remaining":5,"limit_reset":"daily"}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.first?.kind == .daily)
        #expect(reading.windows.first?.duration == 86400)
    }

    @Test func limitResetWeekly() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":10,"limit_remaining":5,"limit_reset":"weekly"}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.first?.kind == .weekly)
        #expect(reading.windows.first?.duration == 604800)
    }

    @Test func limitResetMonthly() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":10,"limit_remaining":5,"limit_reset":"monthly"}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.first?.kind == .monthly)
        #expect(reading.windows.first?.duration == 2592000)
    }

    @Test func limitResetNullDefaultsMonthly() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":10,"limit_remaining":5,"limit_reset":null}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.count == 1)
        #expect(reading.windows.first?.kind == .monthly)
    }

    @Test func limitResetUnknownDefaultsMonthly() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":10,"limit_remaining":5,"limit_reset":"quarterly"}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.first?.kind == .monthly)
    }

    @Test func limitResetFactCapitalized() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":10,"limit_remaining":5,"limit_reset":"weekly"}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.facts.contains(where: { $0.label == "Limit reset" && $0.value == "Weekly" }))
    }

    @Test func remainingGreaterThanLimitClamped() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":50,"limit_remaining":100}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 0)
        #expect(reading.windows.first?.note == "50 of 50 USD left")
    }

    @Test func negativeRemainingClamped() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":50,"limit_remaining":-10}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 1)
        #expect(reading.windows.first?.note == "0 of 50 USD left")
    }

    @Test func usedFallbackWhenRemainingMissing() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":50,"usage":10}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 0.2)
        #expect(reading.windows.first?.note == nil)
    }

    @Test func neitherRemainingNorUsageGivesZero() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":50}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.first?.usedFraction == 0)
    }

    @Test func zeroLimitMeansNoWindow() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":0,"limit_remaining":0}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.isEmpty)
    }

    @Test func negativeLimitMeansNoWindow() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":-5,"limit_remaining":1}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.isEmpty)
    }

    @Test func nonNumericLimitMeansNoWindow() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"limit":"abc","limit_remaining":1}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":1,"total_usage":0}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.isEmpty)
    }

    @Test func factsOrderAndValues() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k","limit":50,"limit_remaining":32.5,"limit_reset":"monthly","usage":17.5,"usage_monthly":17.5}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":100,"total_usage":40}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.facts.map(\.label) == ["Used this month (UTC)", "Used in total", "Limit reset", "Balance"])
        #expect(reading.facts[3].value == "$60.00")
    }

    @Test func transportFailureOnKeyThrowsNetwork() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-OPENROUTER-KEY")
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error is ProviderError)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func detectIgnoresOpenCodeFilesWithoutOpenRouterKey() async {
        let parts = TestEnvironment.make()
        parts.files.setFile(
            URL(fileURLWithPath: "/Users/tester/.config/opencode/keys.env"),
            "OTHER_API_KEY=something\n"
        )
        parts.files.setFile(
            URL(fileURLWithPath: "/Users/tester/.local/share/opencode/auth.json"),
            #"{"anthropic":{"type":"api","key":"FAKE-OTHER"}}"#
        )
        let provider = OpenRouterProvider()
        let result = await provider.detect(in: parts.environment)
        #expect(!result.isDetected)
    }

    @Test func detectAndFetchUseEnvironmentVariableFallback() async throws {
        let parts = TestEnvironment.make(environmentVariables: ["OPENROUTER_API_KEY": "FAKE-ENV-KEY"])
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"env-key","limit":20,"limit_remaining":10,"limit_reset":"monthly"}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":20,"total_usage":10}}
        """)
        let provider = OpenRouterProvider()
        #expect(await provider.detect(in: parts.environment).isDetected)
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.accountLabel == "env-key")
        #expect(parts.http.requests.first?.headers["Authorization"] == "Bearer FAKE-ENV-KEY")
    }

    @Test func keychainAndEnvPrecedenceOverOpenCodeFiles() async throws {
        let parts = TestEnvironment.make(environmentVariables: ["OPENROUTER_API_KEY": "FAKE-ENV-KEY"])
        parts.files.setFile(
            URL(fileURLWithPath: "/Users/tester/.config/opencode/keys.env"),
            "OPENROUTER_API_KEY=FAKE-FILE-KEY\n"
        )
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k","limit":10,"limit_remaining":5}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":10,"total_usage":5}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        _ = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(parts.http.requests.first?.headers["Authorization"] == "Bearer FAKE-ENV-KEY")

        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: "FAKE-KEYCHAIN-KEY")
        _ = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(parts.http.requests.last(where: { $0.url.absoluteString.contains("/key") })?.headers["Authorization"] == "Bearer FAKE-KEYCHAIN-KEY")
    }
}
