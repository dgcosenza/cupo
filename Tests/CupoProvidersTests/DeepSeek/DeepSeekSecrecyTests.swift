import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

@Suite struct DeepSeekSecrecyTests {
    private let key = "FAKE-DEEPSEEK-SECRET-KEY-12345"

    private func thrown(parts: TestParts) async -> (any Error)? {
        do {
            let provider = DeepSeekProvider()
            let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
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
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: key)
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"10.00"}]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        let reading = try await provider.fetchUsage(for: account, in: parts.environment)
        #expect(!String(describing: reading).contains(key))
    }

    @Test func keyNotInDetectionSummary() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: key)
        let detection = await DeepSeekProvider().detect(in: parts.environment)
        #expect(!detection.summary.contains(key))
    }

    @Test func providerHoldsNoStoredProperty() {
        let labels = Mirror(reflecting: DeepSeekProvider()).children.compactMap(\.label)
        #expect(labels == ["kind"])
    }

    @Test func keyNotInErrorWhenServerEchoesIt() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: key)
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 401, json: #"{"message":"bad \#(key)"}"#)
        let error = await thrown(parts: parts)
        #expect(texts(of: error).allSatisfy { !$0.contains(key) })

        let parts2 = TestEnvironment.make()
        parts2.keychain.setItem(service: "Cupo DeepSeek API key", secret: key)
        parts2.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 500, json: #"{"message":"fail \#(key)"}"#)
        let error2 = await thrown(parts: parts2)
        #expect(texts(of: error2).allSatisfy { !$0.contains(key) })

        let parts3 = TestEnvironment.make()
        parts3.keychain.setItem(service: "Cupo DeepSeek API key", secret: key)
        parts3.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: "not json \(key)")
        let error3 = await thrown(parts: parts3)
        #expect(texts(of: error3).allSatisfy { !$0.contains(key) })
    }

    @Test func keyNotInRequestURLAndOnlyInAuthorizationHeader() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: "Cupo DeepSeek API key", secret: key)
        parts.http.on("GET", urlContaining: "api.deepseek.com/user/balance", status: 200, json: """
        {"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"10.00"}]}
        """)
        let provider = DeepSeekProvider()
        let account = AgentAccount(name: "DeepSeek", provider: .deepSeek)
        _ = try await provider.fetchUsage(for: account, in: parts.environment)
        for request in parts.http.requests {
            #expect(!request.url.absoluteString.contains(key))
            let others = request.headers.filter { $0.key.lowercased() != "authorization" }.values
            #expect(others.allSatisfy { !$0.contains(key) })
        }
        #expect(parts.http.requests.first?.headers["Authorization"] == "Bearer " + key)
    }
}
