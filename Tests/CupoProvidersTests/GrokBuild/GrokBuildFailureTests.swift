import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Every row of the failure table: each condition, the one `ProviderError` it becomes, and its exact sentence.
@Suite struct GrokBuildFailureTests {
    /// A rig with a valid sign-in on disk and a billing answer with the given status, body and headers.
    private func signedIn(status: Int = 200, body: String = GrokBuildFixtures.billing, headers: [String: String] = [:]) -> GrokBuildRig {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.serveBilling(status: status, json: body, headers: headers)
        return rig
    }

    /// The error that `fetchUsage` throws, whatever its type. `nil` when it returns a reading.
    private func thrownError(_ rig: GrokBuildRig) async -> (any Error)? {
        do {
            _ = try await GrokBuildProvider().fetchUsage(for: GrokBuildRig.account(), in: rig.environment)
            return nil
        } catch {
            return error
        }
    }

    // MARK: The sign-in

    @Test func aMissingCredentialsFileIsNotInstalledAndNothingIsSent() async {
        let rig = GrokBuildRig()
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == .notInstalled("Grok Build is not signed in on this Mac."))
        #expect(rig.parts.http.requests.isEmpty)
        #expect(rig.runs.runs.isEmpty)
    }

    @Test func aFileWithNoSignInEntryIsSignedOutAndNothingIsSent() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", "{}")
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == .needsAuthentication("Grok Build is signed out. Run `grok login`."))
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func anEntryWithoutAKeyIsSignedOut() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", #"{"https://auth.x.ai::1":{"email":"person@example.com","expires_at":"2026-10-11T21:54:33Z"}}"#)
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == .needsAuthentication("Grok Build is signed out. Run `grok login`."))
    }

    @Test func aMalformedCredentialsFileIsUnreadableAndNothingIsSent() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", "not json at all")
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == .invalidResponse("Grok Build sent a response Cupo could not read."))
        #expect(rig.parts.http.requests.isEmpty)
    }

    // MARK: The billing answer

    @Test func anExpiredSessionWithNoCLIIsExpiredAndNothingIsSent() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:00:00Z"))
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == .needsAuthentication("Grok Build’s session has expired. Run `grok` to renew it."))
        #expect(rig.parts.http.requests.isEmpty)
        #expect(rig.runs.runs.isEmpty)
    }

    @Test func aForbiddenAnswerIsUnavailable() async {
        let error = await signedIn(status: 403, body: "{}").providerError(for: GrokBuildRig.account())
        #expect(error == .unavailable("This Grok account has no Grok Build usage to report."))
    }

    @Test func aRateLimitCarriesTheRetryDelayTheServiceGave() async {
        let error = await signedIn(status: 429, body: "{}", headers: ["Retry-After": "30"]).providerError(for: GrokBuildRig.account())
        #expect(error == .rateLimited(retryAfter: 30))
    }

    @Test func aRateLimitWithoutARetryDelayCarriesNone() async {
        let error = await signedIn(status: 429, body: "{}").providerError(for: GrokBuildRig.account())
        #expect(error == .rateLimited(retryAfter: nil))
    }

    @Test func aRetryDelayThatIsNotANumberIsIgnored() async {
        let error = await signedIn(status: 429, body: "{}", headers: ["Retry-After": "soon"]).providerError(for: GrokBuildRig.account())
        #expect(error == .rateLimited(retryAfter: nil))
    }

    @Test func aRetryDelayThatIsNotAFiniteCountOfSecondsIsDropped() async {
        // The error sentence rounds the delay to an Int, which traps for infinity, NaN and values beyond Int, so
        // such a delay must never reach the error.
        for value in ["inf", "-inf", "nan", "1e20", "9999999999999999999999"] {
            let error = await signedIn(status: 429, body: "{}", headers: ["Retry-After": value]).providerError(for: GrokBuildRig.account())
            #expect(error == .rateLimited(retryAfter: nil), "Retry-After: \(value)")
        }
    }

    @Test func aRetryDelayThatTheSentenceCanShowIsKeptAsItIs() async {
        for (value, seconds) in [("0", 0.0), ("1.5", 1.5), ("3600", 3600.0)] {
            let error = await signedIn(status: 429, body: "{}", headers: ["Retry-After": value]).providerError(for: GrokBuildRig.account())
            #expect(error == .rateLimited(retryAfter: seconds), "Retry-After: \(value)")
        }
    }

    @Test func theSentenceOfARateLimitIsReadableWithAndWithoutADelay() async {
        // Rendering the sentence must never trap, whatever the header said.
        let dropped = await signedIn(status: 429, body: "{}", headers: ["Retry-After": "inf"]).providerError(for: GrokBuildRig.account())
        let kept = await signedIn(status: 429, body: "{}", headers: ["Retry-After": "30"]).providerError(for: GrokBuildRig.account())
        #expect(dropped?.message == "The provider asked Cupo to slow down. It will retry shortly.")
        #expect(kept?.message == "The provider asked Cupo to wait 30 seconds before retrying.")
    }

    @Test func aServerErrorIsTemporarilyUnavailable() async {
        for status in [500, 503, 599] {
            let error = await signedIn(status: status, body: "{}").providerError(for: GrokBuildRig.account())
            #expect(error == .network("Grok Build is temporarily unavailable."), "HTTP \(status)")
        }
    }

    @Test func anyOtherStatusIsAnUnexpectedAnswerThatNamesTheCode() async {
        for status in [204, 302, 404, 418] {
            let error = await signedIn(status: status, body: "{}").providerError(for: GrokBuildRig.account())
            #expect(error == .invalidResponse("Grok Build answered with an unexpected status (HTTP \(status))."), "HTTP \(status)")
        }
    }

    // MARK: The billing body

    @Test func aBodyThatIsNotJSONIsUnreadable() async {
        let error = await signedIn(body: "<html>Gateway</html>").providerError(for: GrokBuildRig.account())
        #expect(error == .invalidResponse("Grok Build sent a response Cupo could not read."))
    }

    @Test func anEmptyBodyIsUnreadable() async {
        let error = await signedIn(body: "").providerError(for: GrokBuildRig.account())
        #expect(error == .invalidResponse("Grok Build sent a response Cupo could not read."))
    }

    @Test func aBodyThatIsNotAnObjectIsUnreadable() async {
        let error = await signedIn(body: "[1, 2]").providerError(for: GrokBuildRig.account())
        #expect(error == .invalidResponse("Grok Build sent a response Cupo could not read."))
    }

    @Test func aBodyWithoutACreditFigureReportsNoCreditUsage() async {
        let error = await signedIn(body: #"{"config":{"isUnifiedBillingUser":true}}"#).providerError(for: GrokBuildRig.account())
        #expect(error == .unavailable("Grok reported no credit usage for this account."))
    }

    @Test func aBodyWithAFigureThatIsNotANumberIsUnreadable() async {
        let error = await signedIn(body: #"{"config":{"creditUsagePercent":"lots"}}"#).providerError(for: GrokBuildRig.account())
        #expect(error == .invalidResponse("Grok Build sent a response Cupo could not read."))
    }

    // MARK: The transport

    @Test func aTransportErrorKeepsItsSentence() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.parts.http.on("GET", urlContaining: "cli-chat-proxy.grok.com/v1/billing") { _ in
            throw ProviderError.network("The request timed out.")
        }
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == .network("The request timed out."))
    }

    @Test func aTransportErrorOfAnotherTypeBecomesANetworkFailure() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.parts.http.on("GET", urlContaining: "cli-chat-proxy.grok.com/v1/billing") { _ in
            throw CocoaError(.fileReadUnknown)
        }
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == .network("The connection failed."))
    }

    @Test func aCancelledRequestEndsWithCancellationAndNotAProviderError() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.parts.http.on("GET", urlContaining: "cli-chat-proxy.grok.com/v1/billing") { _ in
            throw CancellationError()
        }
        let error = await thrownError(rig)
        #expect(error is CancellationError)
        #expect(!(error is ProviderError))
    }
}
