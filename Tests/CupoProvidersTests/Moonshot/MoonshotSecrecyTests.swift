import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The Moonshot API key must never appear in errors or readings.
@Suite struct MoonshotSecrecyTests {
    private let account = AgentAccount(name: "Moonshot", provider: .moonshot)
    private let secret = "sk-moonshot-super-secret"

    @Test func errorsDoNotContainTheKey() async {
        for status in [401, 403, 429, 500, 418] {
            let rig = MoonshotRig()
            rig.installKey(secret)
            rig.answerBalance(status: status, body: "bad")
            do {
                _ = try await MoonshotProvider().fetchUsage(for: account, in: rig.environment)
            } catch let error as ProviderError {
                let text = String(describing: error)
                #expect(!text.contains(secret))
            } catch {}
        }
    }

    @Test func readingDoesNotContainTheKey() async throws {
        let rig = MoonshotRig()
        rig.installKey(secret)
        rig.answerBalance()
        let reading = try await MoonshotProvider().fetchUsage(for: account, in: rig.environment)
        let text = String(describing: reading)
        #expect(!text.contains(secret))
    }
}
