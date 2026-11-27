import Foundation
import Testing
import CupoCore
import CupoTestSupport
import CupoProviders

/// The offline detection check: a keychain item or `~/.claude/.credentials.json` means Claude Code is detected.
@Suite struct ClaudeCodeDetectTests {
    private let keychainMessage = "The keychain item could not be read. Unlock your keychain and try again."

    @Test func aKeychainItemIsFound() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: ClaudeCodeTestSupport.secret())

        let result = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(result == DetectionResult.found("Signed in — credentials found in the keychain."))
    }

    @Test func theCredentialsFileIsFoundWhenTheKeychainHasNoItem() async {
        let parts = TestEnvironment.make()
        parts.files.setFile(parts.environment.home(".claude", ".credentials.json"), ClaudeCodeTestSupport.secret())

        let result = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(result == DetectionResult.found("Signed in — credentials found in ~/.claude."))
    }

    @Test func withNeitherSourceClaudeCodeIsNotDetected() async {
        let parts = TestEnvironment.make()

        let result = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(result == DetectionResult.notFound("Claude Code is not signed in on this Mac."))
        #expect(result.isDetected == false)
    }

    @Test func aKeychainErrorCountsAsNotFound() async {
        let parts = TestEnvironment.make()
        parts.keychain.error = .needsAuthentication(keychainMessage)

        let result = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(result == DetectionResult.notFound("Claude Code is not signed in on this Mac."))
    }

    @Test func aKeychainErrorDoesNotHideTheCredentialsFile() async {
        let parts = TestEnvironment.make()
        parts.keychain.error = .needsAuthentication(keychainMessage)
        parts.files.setFile(parts.environment.home(".claude", ".credentials.json"), ClaudeCodeTestSupport.secret())

        let result = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(result == DetectionResult.found("Signed in — credentials found in ~/.claude."))
    }

    @Test func aKeychainItemCountsEvenWhenItsContentsAreNotUsable() async {
        // Detection is an existence check. Whether the sign-in is usable is decided when usage is fetched.
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: "not json")

        let result = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(result.isDetected)
    }

    @Test func detectionMakesNoRequestAndRunsNoTool() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: ClaudeCodeTestSupport.secret())
        ClaudeCodeTestSupport.installCLI(parts)

        _ = await ClaudeCodeProvider().detect(in: parts.environment)

        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
    }
}
