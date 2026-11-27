import Foundation
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Fakes for SiliconFlow tests: a key in the keychain and the user-info endpoint answering from a fixture.
struct SiliconFlowRig {
    static let service = SiliconFlowMessage.defaultKeychainService
    static let apiKey = "sk-siliconflow-test-key"

    let parts: TestParts

    init(now: Date = TestEnvironment.referenceNow) {
        parts = TestEnvironment.make(now: now)
    }

    var environment: ProviderEnvironment { parts.environment }

    func installKey(_ key: String = apiKey, service: String = service) {
        parts.keychain.setItem(service: service, secret: key)
    }

    func answerUserInfo(status: Int = 200, body: String = SiliconFlowFixtures.userInfo, headers: [String: String] = [:]) {
        parts.http.on("GET", urlContaining: "api.siliconflow.com/v1/user/info", status: status, json: body, headers: headers)
    }
}
