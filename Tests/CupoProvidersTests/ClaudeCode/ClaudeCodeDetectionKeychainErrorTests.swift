import Foundation
import Testing
import CupoCore
import CupoTestSupport
import CupoProviders

/// A keychain that cannot answer the existence check counts as no sign-in there, and the answer is given without
/// reading the secret (F7, docs/PROVIDERS.md: "A keychain error counts as not found").
@Suite struct ClaudeCodeDetectionKeychainErrorTests {
    @Test func aKeychainThatCannotAnswerDoesNotCountAsASignIn() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: ClaudeCodeTestSupport.secret())
        parts.keychain.error = ProviderError.needsAuthentication(
            "The keychain item could not be read. Unlock your keychain and try again."
        )

        let result = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(!result.isDetected)
        #expect(parts.keychain.secretReadCount == 0)
    }
}
