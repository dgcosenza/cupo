import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

@Suite struct OpenRouterSecrecyTests {
    private let key = "FAKE-OPENROUTER-SECRET-KEY-12345"

    private func thrown(parts: TestParts) async -> (any Error)? {
        do {
            let provider = OpenRouterProvider()
            let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
            _ = try await provider.fetchUsage(for: account, in: parts.environment)
            return nil
        } catch {
            return error
        }
    }

    private func texts(of error: (any Error)?) -> [String] {
        guard let error else { return [] }
        var result = [String(describing: error)]
        if let providerError = error as? ProviderError {
            result.append(providerError.message)
        }
        return result
    }

    @Test func keyNotInReading() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: key)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k","limit":50,"limit_remaining":32.5,"limit_reset":"monthly","usage":17.5,"usage_monthly":17.5}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":100,"total_usage":40}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(!String(describing: reading).contains(key))
    }

    @Test func keyNotInDetectionSummary() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: key)
        let detection = await OpenRouterProvider().detect(in: parts.environment)
        #expect(!detection.summary.contains(key))
    }

    @Test func providerHoldsNoStoredProperty() {
        let labels = Mirror(reflecting: OpenRouterProvider()).children.compactMap(\.label)
        #expect(labels == ["kind"])
    }

    @Test func keyNotInErrorWhenServerEchoesIt() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: key)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 401, json: #"{"message":"bad \#(key)"}"#)
        let error = await thrown(parts: parts)
        #expect(texts(of: error).allSatisfy { !$0.contains(key) })

        let parts2 = TestEnvironment.make()
        parts2.keychain.setItem(service: "Cupo OpenRouter API key", secret: key)
        parts2.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 500, json: #"{"message":"fail \#(key)"}"#)
        let error2 = await thrown(parts: parts2)
        #expect(texts(of: error2).allSatisfy { !$0.contains(key) })

        let parts3 = TestEnvironment.make()
        parts3.keychain.setItem(service: "Cupo OpenRouter API key", secret: key)
        parts3.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: "not json \(key)")
        let error3 = await thrown(parts: parts3)
        #expect(texts(of: error3).allSatisfy { !$0.contains(key) })
    }

    @Test func keyNotInRequestURLAndOnlyInAuthorizationHeader() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo OpenRouter API key", secret: key)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: 200, json: """
        {"data":{"label":"k","limit":50,"limit_remaining":32.5,"limit_reset":"monthly","usage":17.5,"usage_monthly":17.5}}
        """)
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: 200, json: """
        {"data":{"total_credits":100,"total_usage":40}}
        """)
        let provider = OpenRouterProvider()
        let account = AgentAccount(name: "OpenRouter", provider: .openRouter)
        _ = try await provider.fetchUsage(for: account, in: parts.environment)
        for request in parts.http.requests {
            #expect(!request.url.absoluteString.contains(key))
            let others = request.headers.filter { $0.key.lowercased() != "authorization" }.values
            #expect(others.allSatisfy { !$0.contains(key) })
        }
        #expect(parts.http.requests.first?.headers["Authorization"] == "Bearer " + key)
    }
}
