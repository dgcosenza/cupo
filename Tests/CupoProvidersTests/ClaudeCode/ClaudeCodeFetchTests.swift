import Foundation
import Testing
import CupoCore
import CupoTestSupport
import CupoProviders

/// The request sent to the usage endpoint, the readings it produces and the status rules of docs/PROVIDERS.md (P1).
@Suite struct ClaudeCodeFetchTests {
    private let unreadable = ProviderError.invalidResponse("Claude Code sent a response Cupo could not read.")
    private let noLimits = ProviderError.unavailable("This Claude account reports no usage limits.")

    /// A parts set whose keychain holds the fixture sign-in and whose usage endpoint answers `status` with `body`.
    private func partsAnswering(_ status: Int, body: String = "", headers: [String: String] = [:]) -> TestParts {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: ClaudeCodeTestSupport.secret())
        parts.http.on("GET", urlContaining: ClaudeCodeTestSupport.usageEndpointFragment,
                      status: status, json: body, headers: headers)
        return parts
    }

    /// The error a fetch against `parts` throws, or `nil`.
    private func outcome(_ parts: TestParts) async -> (any Error)? {
        await ClaudeCodeTestSupport.thrownError { try await ClaudeCodeTestSupport.fetch(parts) }
    }

    // MARK: the request

    @Test func theRequestIsAGetToTheUsageEndpointWithExactlyTheDocumentedHeaders() async throws {
        let parts = partsAnswering(200, body: ClaudeCodeFixtures.usageMain)

        _ = try await ClaudeCodeTestSupport.fetch(parts)

        let sent = try #require(parts.http.requests.first)
        #expect(parts.http.requests.count == 1)
        #expect(sent.method == "GET")
        #expect(sent.url.absoluteString == "https://api.anthropic.com/api/oauth/usage")
        #expect(sent.body == nil)
        #expect(sent.headers == [
            "Authorization": "Bearer FAKE-CLAUDE-ACCESS-TOKEN",
            "anthropic-beta": "oauth-2025-04-20",
            "User-Agent": ProviderEnvironment.defaultUserAgent,
            "Accept": "application/json",
        ])
    }

    @Test func theUserAgentIsTheEnvironmentsOwn() async throws {
        let parts = partsAnswering(200, body: ClaudeCodeFixtures.usageMain)
        let base = parts.environment
        let environment = ProviderEnvironment(
            http: base.http, files: base.files, keychain: base.keychain, processes: base.processes,
            homeDirectory: base.homeDirectory, now: base.now, userAgent: "Cupo/test (macOS)"
        )
        _ = try await ClaudeCodeProvider().fetchUsage(for: ClaudeCodeTestSupport.account(), in: environment)
        #expect(parts.http.requests.first?.headers["User-Agent"] == "Cupo/test (macOS)")
    }

    // MARK: readings from the fixtures

    @Test func theMainFixtureIsReadWithTheProPlan() async throws {
        let reading = try await ClaudeCodeTestSupport.fetch(partsAnswering(200, body: ClaudeCodeFixtures.usageMain))
        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(reading.planName == "Pro")
        #expect(reading.accountLabel == nil)
        #expect(reading.facts.isEmpty)
        #expect(reading.source == .liveAPI)
        #expect(reading.dataAsOf == nil)
    }

    @Test func theMaxPlanFixtureTakesItsPlanFromTheSignIn() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(subscriptionType: "max", rateLimitTier: "default_claude_max_5x"))
        parts.http.on("GET", urlContaining: ClaudeCodeTestSupport.usageEndpointFragment, status: 200, json: ClaudeCodeFixtures.usageMaxPlan)

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.windows.map(\.id) == ["five_hour", "weekly", "weekly_opus", "weekly_sonnet"])
        #expect(reading.planName == "Max 5\u{00D7}")
        #expect(reading.facts == [UsageFact(label: "Extra usage", value: "25% of the monthly limit used")])
        #expect(reading.source == .liveAPI)
    }

    @Test func aMax20xTierNamesThePlanAsMax20x() async throws {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService,
                               secret: ClaudeCodeTestSupport.secret(subscriptionType: "max", rateLimitTier: "default_claude_max_20x"))
        parts.http.on("GET", urlContaining: ClaudeCodeTestSupport.usageEndpointFragment, status: 200, json: ClaudeCodeFixtures.usageMaxPlan)

        let reading = try await ClaudeCodeTestSupport.fetch(parts)

        #expect(reading.planName == "Max 20\u{00D7}")
    }

    @Test func theIdleFixtureIsReadWithItsUnstartedWindow() async throws {
        let reading = try await ClaudeCodeTestSupport.fetch(partsAnswering(200, body: ClaudeCodeFixtures.usageIdle))
        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(reading.windows.first?.resetsAt == nil)
        #expect(reading.windows.first?.note == "Starts with your next request")
        #expect(reading.planName == "Pro")
    }

    @Test func theLimitsOnlyFixtureIsReadFromTheLimitsArray() async throws {
        let reading = try await ClaudeCodeTestSupport.fetch(partsAnswering(200, body: ClaudeCodeFixtures.usageLimitsOnly))
        #expect(reading.windows.map(\.id) == ["five_hour", "weekly", "weekly_opus"])
        #expect(reading.planName == "Pro")
    }

    // MARK: status rules

    @Test func status403IsUnavailableWithTheUsageAccessSentence() async {
        let error = await outcome(partsAnswering(403, body: "{}"))
        #expect((error as? ProviderError) == ProviderError.unavailable("This Claude sign-in does not include usage access."))
    }

    @Test func status429CarriesTheRetryAfterSeconds() async {
        let error = await outcome(partsAnswering(429, headers: ["Retry-After": "120"]))
        #expect((error as? ProviderError) == ProviderError.rateLimited(retryAfter: 120))
    }

    @Test func status429WithoutRetryAfterHasNoDelay() async {
        let error = await outcome(partsAnswering(429))
        #expect((error as? ProviderError) == ProviderError.rateLimited(retryAfter: nil))
    }

    @Test func statuses500To599AreTemporarilyUnavailable() async {
        for status in [500, 503, 599] {
            let error = await outcome(partsAnswering(status))
            #expect((error as? ProviderError) == ProviderError.network("Claude Code is temporarily unavailable."))
        }
    }

    @Test func otherStatusesAreUnexpectedAndNameTheCode() async {
        for status in [204, 302, 404, 418] {
            let error = await outcome(partsAnswering(status))
            #expect((error as? ProviderError) == ProviderError.invalidResponse("Claude Code answered with an unexpected status (HTTP \(status))."))
        }
    }

    @Test func aBodyThatIsNotJSONIsUnreadable() async {
        let error = await outcome(partsAnswering(200, body: "<html>maintenance</html>"))
        #expect((error as? ProviderError) == unreadable)
    }

    @Test func aBodyWithNoWindowsIsUnavailable() async {
        let error = await outcome(partsAnswering(200, body: "{}"))
        #expect((error as? ProviderError) == noLimits)
    }

    // MARK: transport

    @Test func aTransportFailureIsPassedThroughUnchanged() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: ClaudeCodeTestSupport.secret())
        parts.http.on("GET", urlContaining: ClaudeCodeTestSupport.usageEndpointFragment) { _ in
            throw ProviderError.network("The request timed out.")
        }
        let error = await outcome(parts)
        #expect((error as? ProviderError) == ProviderError.network("The request timed out."))
    }

    @Test func aNonProviderErrorFromTheTransportBecomesANetworkFailure() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: ClaudeCodeTestSupport.secret())
        parts.http.on("GET", urlContaining: ClaudeCodeTestSupport.usageEndpointFragment) { _ in
            throw CocoaError(.fileReadUnknown)
        }
        let error = await outcome(parts)
        #expect((error as? ProviderError) == ProviderError.network("The connection failed."))
    }

    @Test func cancellationIsRethrownAsCancellationNotAsAProviderFailure() async {
        let parts = TestEnvironment.make()
        parts.keychain.setItem(service: ClaudeCodeTestSupport.keychainService, secret: ClaudeCodeTestSupport.secret())
        parts.http.on("GET", urlContaining: ClaudeCodeTestSupport.usageEndpointFragment) { _ in
            throw CancellationError()
        }
        let error = await outcome(parts)
        #expect(error is CancellationError)
    }
}
