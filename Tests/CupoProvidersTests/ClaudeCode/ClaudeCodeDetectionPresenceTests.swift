import Foundation
import Testing
import CupoCore
import CupoTestSupport
import CupoProviders

/// Detection asks the keychain only whether the sign-in exists; the tokens are not moved into memory for that (F7).
@Suite struct ClaudeCodeDetectionPresenceTests {
    @Test func detectionReadsNoSecretWhenTheKeychainItemExists() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: ClaudeCodeTestSupport.secret())

        let result = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(result.isDetected)
        #expect(parts.keychain.secretReadCount == 0)
        #expect(parts.keychain.lookupCount == 1)
    }

    @Test func detectionReadsNoSecretWhenTheKeychainHasNoItem() async {
        let parts = TestEnvironment.make()

        let result = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(!result.isDetected)
        #expect(parts.keychain.secretReadCount == 0)
    }
}
