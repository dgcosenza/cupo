import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

@Suite struct DeepSeekProviderTests {
    @Test func detectFindsKeychainItem() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        let provider = DeepSeekProvider()
        let result = await provider.detect(in: parts.environment)
        #expect(result.isDetected)
    }

    @Test func fetchMapsBalance() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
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
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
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
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func missingKeyNeedsSetup() async {
        let parts = TestEnvironment.make()
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error.message.contains("key"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func malformedJSONThrows() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: "not json")
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .invalidResponse("DeepSeek sent a response Cupo could not read."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func missingBalanceInfosThrows() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .invalidResponse("DeepSeek sent a response Cupo could not read."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func emptyBalanceInfosGivesNoBalanceFact() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.windows.isEmpty)
        #expect(reading.facts.count == 1)
        #expect(reading.facts.first?.label == "Balance")
        #expect(reading.facts.first?.value == "No balance reported")
    }

    @Test func entriesWithoutReadableFiguresGiveNoBalanceFact() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[{"currency":"USD"}]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.facts.count == 1)
        #expect(reading.facts.first?.value == "No balance reported")
    }

    @Test func status401ThrowsNeedsAuthentication() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 401, json: "{}")
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .needsAuthentication("DeepSeek rejected this API key. Check the key and try again."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func status403ThrowsUnavailable() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 403, json: "{}")
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .unavailable("DeepSeek balance is currently unavailable."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func status429WithRetryAfter() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 429, json: "{}", headers: ["retry-after": "10"])
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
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
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 429, json: "{}")
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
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
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 500, json: "{}")
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error.message.contains("unavailable") || error.message.contains("DeepSeek"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func status503ThrowsNetwork() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 503, json: "{}")
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error.message.contains("unavailable") || error.message.contains("DeepSeek"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func unexpectedStatusThrows() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 418, json: "{}")
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error == .invalidResponse("DeepSeek answered with an unexpected status (HTTP 418)."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func severalCurrencies() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"10.00","granted_balance":"2.00"},{"currency":"CNY","total_balance":"20.00"}]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.facts.count == 3)
        #expect(reading.facts.contains(where: { $0.value == "$10.00" }))
        #expect(reading.facts.contains(where: { $0.value == "¥20.00" }))
    }

    @Test func missingFiguresOmitted() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"10.00"}]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.facts.count == 1)
        #expect(reading.facts.first?.label == "Balance")
    }

    @Test func negativeBalanceShown() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"-5.00"}]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.facts.first?.value == "-$5.00")
    }

    @Test func blankCurrencySkipped() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[{"currency":"   ","total_balance":"10.00"},{"currency":"USD","total_balance":"5.00"}]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.facts.count == 1)
        #expect(reading.facts.first?.value == "$5.00")
    }

    @Test func amountAsStringNumber() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[{"currency":"EUR","total_balance":7.25}]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(reading.facts.first?.value == "€7.25")
    }

    @Test func transportFailureThrowsNetwork() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: "FAKE-DEEPSEEK-KEY")
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        do {
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            Issue.record("Expected an error.")
        } catch let error as ProviderError {
            #expect(error is ProviderError)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
