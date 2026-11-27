import Foundation
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Fakes for Moonshot tests: a key in the keychain and the balance endpoint answering from a fixture.
struct MoonshotRig {
    /// The default keychain service the provider reads.
    static let service = MoonshotMessage.defaultKeychainService
    /// A fake API key stored in the keychain.
    static let apiKey = "sk-moonshot-test-key"

    let parts: TestParts

    init(now: Date = TestEnvironment.referenceNow) {
        parts = TestEnvironment.make(now: now)
    }

    var environment: ProviderEnvironment { parts.environment }

    /// Stores the API key in the keychain.
    func installKey(_ key: String = apiKey, service: String = service) {
        parts.keychain.setItem(service: service, secret: key)
    }

    /// Answers every request to the balance endpoint with `status`, `body` and `headers`.
    func answerBalance(status: Int = 200, body: String = MoonshotFixtures.balance, headers: [String: String] = [:]) {
        parts.http.on("GET", urlContaining: "api.moonshot.ai/v1/users/me/balance", status: status, json: body, headers: headers)
    }
}
