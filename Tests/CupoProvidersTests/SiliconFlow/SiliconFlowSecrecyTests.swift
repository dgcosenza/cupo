import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The SiliconFlow API key must never appear in errors or readings.
@Suite struct SiliconFlowSecrecyTests {
    private let account = AgentAccount(name: "SiliconFlow", provider: .siliconFlow)
    private let secret = "sk-siliconflow-super-secret"

    @Test func errorsDoNotContainTheKey() async {
        for status in [401, 403, 429, 500, 418] {
            let rig = SiliconFlowRig()
            rig.installKey(secret)
            rig.answerUserInfo(status: status, body: "bad")
            do {
                _ = try await SiliconFlowProvider().fetchUsage(for: account, in: rig.environment)
            } catch let error as ProviderError {
                let text = String(describing: error)
                #expect(!text.contains(secret))
            } catch {}
        }
    }

    @Test func readingDoesNotContainTheKey() async throws {
        let rig = SiliconFlowRig()
        rig.installKey(secret)
        rig.answerUserInfo()
        let reading = try await SiliconFlowProvider().fetchUsage(for: account, in: rig.environment)
        let text = String(describing: reading)
        #expect(!text.contains(secret))
    }
}
