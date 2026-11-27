import Foundation
import Testing
import CupoCore
import CupoTestSupport
import CupoProviders

/// A fake secret must never reach an error, a reading or a detection summary, whatever the server echoes back
/// and whatever the CLI prints. Each test makes the failing response carry the fake tokens on purpose, and also
/// checks the exact error, so the test cannot pass by reaching some other failure.
@Suite struct ClaudeCodeSecretTests {
    /// A response body that echoes both fake tokens, as a misbehaving server might.
    private let echoingBody = #"{"error":"FAKE-CLAUDE-ACCESS-TOKEN","refresh":"FAKE-CLAUDE-REFRESH-TOKEN"}"#
    private let rejected = ProviderError.needsAuthentication("Claude Code’s session was rejected. Open Claude Code to sign in again.")
    private let expired = ProviderError.needsAuthentication("Claude Code’s session has expired. Open Claude Code to renew it.")
    private let forbidden = ProviderError.unavailable("This Claude sign-in does not include usage access.")
    private let temporarilyDown = ProviderError.network("Claude Code is temporarily unavailable.")
    private let unexpectedStatus = ProviderError.invalidResponse("Claude Code answered with an unexpected status (HTTP 418).")
    private let unreadable = ProviderError.invalidResponse("Claude Code sent a response Cupo could not read.")
    private let noLimits = ProviderError.unavailable("This Claude account reports no usage limits.")

    private func signedInParts() -> TestParts {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: ClaudeCodeTestSupport.secret())
        return parts
    }

    private func outcome(_ parts: TestParts) async -> (any Error)? {
        await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }
    }

    @Test func aRejectedSignInNeverEchoesItsTokens() async {
        let parts = signedInParts()
        ClaudeCodeTestSupport.installCLI(parts, writing: ClaudeCodeTestSupport.secret(accessToken: ClaudeCodeTestSupport.renewedAccessToken))
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(401, body: echoingBody) }

        let error = await outcome(parts)

        #expect((error as? ProviderError) == rejected)
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func aForbiddenResponseNeverEchoesItsTokens() async {
        let parts = signedInParts()
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(403, body: echoingBody) }

        let error = await outcome(parts)

        #expect((error as? ProviderError) == forbidden)
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func aServerErrorNeverEchoesItsTokens() async {
        let parts = signedInParts()
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(503, body: echoingBody) }

        let error = await outcome(parts)

        #expect((error as? ProviderError) == temporarilyDown)
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func aRateLimitResponseNeverEchoesItsTokens() async {
        let parts = signedInParts()
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in
            ClaudeCodeTestSupport.response(429, body: echoingBody, headers: ["Retry-After": "30"])
        }

        let error = await outcome(parts)

        #expect((error as? ProviderError) == ProviderError.rateLimited(retryAfter: 30))
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func anUnexpectedStatusNeverEchoesAHeaderOrBody() async {
        let parts = signedInParts()
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in
            ClaudeCodeTestSupport.response(418, body: echoingBody, headers: ["X-Echo": "FAKE-CLAUDE-ACCESS-TOKEN"])
        }

        let error = await outcome(parts)

        #expect((error as? ProviderError) == unexpectedStatus)
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func anUnreadableBodyNeverEchoesItsTokens() async {
        let parts = signedInParts()
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in
            ClaudeCodeTestSupport.response(200, body: "FAKE-CLAUDE-ACCESS-TOKEN is not JSON")
        }

        let error = await outcome(parts)

        #expect((error as? ProviderError) == unreadable)
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func aBodyWithoutWindowsNeverEchoesItsTokens() async {
        let parts = signedInParts()
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in
            ClaudeCodeTestSupport.response(200, body: #"{"iguana_necktie":"FAKE-CLAUDE-REFRESH-TOKEN"}"#)
        }

        let error = await outcome(parts)

        #expect((error as? ProviderError) == noLimits)
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func aMalformedSignInNeverEchoesItsContents() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: #"{"claudeAiOauth":{"accessToken":"FAKE-CLAUDE-ACCESS-TOKEN","refreshToken":"FAKE-CLAUDE-REFRESH-TOKEN""#)

        let error = await outcome(parts)

        #expect((error as? ProviderError) == ProviderError.needsAuthentication("Claude Code is signed out. Open Claude Code to sign in."))
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func aRenewalThatFailsNeverEchoesTheCLIOutput() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(expiresAt: ClaudeCodeTestSupport.pastExpiry))
        parts.processes.setTool("claude", at: ClaudeCodeTestSupport.claudeExecutable)
        parts.processes.onRun(tool: "claude") { _, _ in
            ProcessOutput(
                exitCode: 1,
                stdout: Data("FAKE-CLAUDE-ACCESS-TOKEN".utf8),
                stderr: Data("FAKE-CLAUDE-REFRESH-TOKEN was rejected".utf8)
            )
        }

        let error = await outcome(parts)

        #expect((error as? ProviderError) == expired)
        expectClaudeErrorWithoutSecrets(error)
    }

    @Test func aSuccessfulReadingCarriesNoSecret() async throws {
        let parts = signedInParts()
        ClaudeCodeTestSupport.routeUsage(parts.http) { _ in ClaudeCodeTestSupport.response(200, body: ClaudeCodeFixtures.usageMaxPlan) }

        let reading = try await ClaudeCodeTestSupport.fetch(parts)
        let described = String(describing: reading)

        for secret in claudeCodeFakeSecrets {
            #expect(!described.contains(secret))
        }
    }

    @Test func theDetectionSummariesCarryNoSecret() async {
        let parts = signedInParts()
        let found = await ClaudeCodeProvider().detect(in: parts.environment)
        #expect(!found.summary.contains("FAKE-CLAUDE"))
        #expect(!String(describing: found).contains("FAKE-CLAUDE"))
    }
}
