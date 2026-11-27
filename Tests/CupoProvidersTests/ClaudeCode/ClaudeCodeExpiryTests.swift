import Foundation
import Testing
import CupoCore
import CupoTestSupport
import CupoProviders

/// When a Claude Code session counts as expired: within the next 60 seconds, or already past. Expiry is read as
/// Unix milliseconds. No CLI is installed in these tests, so an expired session surfaces as `sessionExpired`.
@Suite struct ClaudeCodeExpiryTests {
    private let expiredMessage = "Claude Code’s session has expired. Open Claude Code to renew it."

    /// `expiresAt` in Unix milliseconds for an instant `seconds` after `TestEnvironment.referenceNow`.
    private func expiry(afterReference seconds: Int) -> Int {
        (1_791_734_000 + seconds) * 1_000
    }

    private func fetchOutcome(expiresAt milliseconds: Int) async -> (any Error)? {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(expiresAt: milliseconds))
        parts.http.on("GET", urlContaining: ClaudeCodeTestSupport.usageEndpointFragment, status: 200, json: ClaudeCodeFixtures.usageMain)
        return await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }
    }

    @Test func aSessionEndingExactlySixtySecondsAheadCountsAsExpired() async {
        let error = await fetchOutcome(expiresAt: expiry(afterReference: 60))
        #expect((error as? ProviderError) == ProviderError.needsAuthentication(expiredMessage))
    }

    @Test func aSessionEndingSixtyOneSecondsAheadIsUsed() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(expiresAt: expiry(afterReference: 61)))
        parts.http.on("GET", urlContaining: ClaudeCodeTestSupport.usageEndpointFragment, status: 200, json: ClaudeCodeFixtures.usageMain)

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(parts.http.requests.count == 1)
    }

    @Test func expiryIsReadAsMillisecondsSoThirtySecondsAheadIsExpired() async {
        // Read as seconds, this value would lie far in the future and the session would look valid.
        let error = await fetchOutcome(expiresAt: expiry(afterReference: 30))
        #expect((error as? ProviderError) == ProviderError.needsAuthentication(expiredMessage))
    }

    @Test func aSessionThatEndedLongAgoIsExpired() async {
        let error = await fetchOutcome(expiresAt: ClaudeCodeTestSupport.pastExpiry)
        #expect((error as? ProviderError) == ProviderError.needsAuthentication(expiredMessage))
    }
}
