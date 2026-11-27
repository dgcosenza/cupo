import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Answers one route in turn: each call takes the next response, and the last response repeats.
private final class GeminiCLIScriptedAnswers: @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [HTTPResponse]

    init(_ responses: [HTTPResponse]) {
        self.responses = responses
    }

    func next() -> HTTPResponse {
        lock.lock()
        defer { lock.unlock() }
        if responses.count > 1 {
            return responses.removeFirst()
        }
        return responses.first ?? HTTPResponse(status: 500)
    }
}

/// Stands in for a transport whose task was cancelled.
private struct GeminiCLICancelledHTTPClient: HTTPClient {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        throw CancellationError()
    }
}

/// Every row of the Gemini CLI failure table, with the exact sentence each one gives.
@Suite struct GeminiCLIFailureTests {
    private let provider = GeminiCLIProvider()
    private let tokenURL = "https://oauth2.googleapis.com/token"
    private let loadURL = "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist"
    private let quotaURL = "https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuota"

    /// The CLI and its sign-in, with no endpoint routed. The sign-in is expired unless `oauth` says otherwise.
    private func bare(oauth: String = GeminiCLIFixtures.oauthCreds) -> TestParts {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts, contents: oauth)
        GeminiCLIFixtures.installCLI(in: parts)
        return parts
    }

    private func fetch(_ parts: TestParts) async throws -> ProviderReading {
        try await provider.fetchUsage(for: GeminiCLIFixtures.account(), in: parts.environment)
    }

    private func failure(_ parts: TestParts) async -> ProviderError? {
        await GeminiCLIFixtures.providerFailure { try await fetch(parts) }
    }

    /// A sign-in whose stored access token is valid for an hour.
    private var validSession: String {
        GeminiCLIFixtures.oauthCredsExpiring(
            atMilliseconds: GeminiCLIFixtures.milliseconds(TestEnvironment.referenceNow.addingTimeInterval(3_600)))
    }

    private func body(_ json: String) -> HTTPResponse {
        HTTPResponse(status: 200, body: Data(json.utf8))
    }

    // MARK: Sign-in files

    @Test func otherSignInTypesAreUnavailableBeforeAnyRequest() async {
        for selected in ["gemini-api-key", "vertex-ai", "cloud-shell"] {
            let parts = bare()
            parts.files.setFile(GeminiCLIFixtures.geminiHome.appendingPathComponent("settings.json"),
                                #"{"security":{"auth":{"selectedType":"\#(selected)"}}}"#)
            GeminiCLIFixtures.routeAPI(in: parts)
            let error = await failure(parts)
            #expect(error == .unavailable(GeminiCLIMessage.otherSignIn))
            #expect(parts.http.requests.isEmpty)
        }
    }

    @Test func personalGoogleSignInTypeProceeds() async throws {
        let parts = bare()
        parts.files.setFile(GeminiCLIFixtures.geminiHome.appendingPathComponent("settings.json"),
                            #"{"security":{"auth":{"selectedType":"oauth-personal"}}}"#)
        GeminiCLIFixtures.routeAPI(in: parts)
        let reading = try await fetch(parts)
        #expect(reading.planName == "Google AI Pro")
    }

    @Test func aBlankSelectedTypeIsAStringOtherThanOAuthPersonal() async {
        for selected in ["", "   "] {
            let parts = bare()
            parts.files.setFile(GeminiCLIFixtures.geminiHome.appendingPathComponent("settings.json"),
                                #"{"security":{"auth":{"selectedType":"\#(selected)"}}}"#)
            GeminiCLIFixtures.routeAPI(in: parts)
            let error = await failure(parts)
            #expect(error == .unavailable(GeminiCLIMessage.otherSignIn))
            #expect(parts.http.requests.isEmpty)
        }
    }

    @Test func unreadableOrOddSettingsDoNotBlockTheSignIn() async throws {
        let oddSettings = [
            "{not json",
            #"{"security":{"auth":{"selectedType":3}}}"#,
            #"{"unrelated":true}"#,
        ]
        for contents in oddSettings {
            let parts = bare()
            parts.files.setFile(GeminiCLIFixtures.geminiHome.appendingPathComponent("settings.json"), contents)
            GeminiCLIFixtures.routeAPI(in: parts)
            let reading = try await fetch(parts)
            #expect(reading.planName == "Google AI Pro")
        }
    }

    @Test func missingSignInFileIsNotInstalled() async {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installCLI(in: parts)
        GeminiCLIFixtures.routeAPI(in: parts)
        let error = await failure(parts)
        #expect(error == .notInstalled(GeminiCLIMessage.notSignedIn))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func signInFileThatIsNotJSONIsInvalid() async {
        let parts = bare(oauth: #"{"access_token":"#)
        GeminiCLIFixtures.routeAPI(in: parts)
        let error = await failure(parts)
        #expect(error == .invalidResponse(GeminiCLIMessage.unreadable))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func signInFileThatIsAJSONArrayIsInvalid() async {
        let parts = bare(oauth: "[]")
        let error = await failure(parts)
        #expect(error == .invalidResponse(GeminiCLIMessage.unreadable))
    }

    // MARK: Renewal

    @Test func expiredSessionWithoutRefreshTokenNeedsSignInWithoutRequests() async {
        let oauth = GeminiCLIFixtures.oauthCreds.replacingOccurrences(of: #","refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN""#, with: "")
        let parts = bare(oauth: oauth)
        GeminiCLIFixtures.routeAPI(in: parts)
        let error = await failure(parts)
        #expect(error == .needsAuthentication(GeminiCLIMessage.sessionExpired))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func expiredSessionWithoutTheCLIIsSessionExpiredWithoutRequests() async {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts)
        GeminiCLIFixtures.routeAPI(in: parts)
        let error = await failure(parts)
        #expect(error == .needsAuthentication(GeminiCLIMessage.sessionExpired))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func expiredSessionWhoseCLIHoldsNoOAuthClientIsSessionExpired() async {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts)
        GeminiCLIFixtures.installCLI(in: parts, script: "console.log('no client is named in this script');")
        GeminiCLIFixtures.routeAPI(in: parts)
        let error = await failure(parts)
        #expect(error == .needsAuthentication(GeminiCLIMessage.sessionExpired))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func tokenEndpointRejectingTheRefreshTokenNeedsSignInAndNeverEchoesTheBody() async {
        for status in [400, 401] {
            let parts = bare()
            parts.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: status,
                          json: #"{"error":"invalid_grant","error_description":"FAKE-GOOGLE-REFRESH-TOKEN"}"#)
            let error = await failure(parts)
            #expect(error == .needsAuthentication(GeminiCLIMessage.signInExpired))
            #expect(parts.http.requests.map { $0.url.absoluteString } == [tokenURL])
        }
    }

    @Test func tokenEndpointServerErrorIsTemporarilyUnavailable() async {
        let parts = bare()
        parts.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 503, json: "")
        let error = await failure(parts)
        #expect(error == .network(GeminiCLIMessage.temporarilyUnavailable))
    }

    @Test func tokenEndpointRateLimitCarriesRetryAfter() async {
        let parts = bare()
        parts.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 429, json: "{}",
                      headers: ["Retry-After": "30"])
        let error = await failure(parts)
        #expect(error == .rateLimited(retryAfter: 30))
    }

    @Test func tokenEndpointForbiddenIsASignInThatHasExpiredNotAMissingLicense() async {
        // Google refuses the renewal itself here, so the sign-in must be renewed; the license sentence is for Code Assist.
        let parts = bare()
        parts.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 403,
                      json: #"{"error":"unauthorized_client"}"#)
        let error = await failure(parts)
        #expect(error == .needsAuthentication(GeminiCLIMessage.signInExpired))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [tokenURL])
    }

    @Test func tokenEndpointOtherStatusIsAnUnexpectedStatus() async {
        let parts = bare()
        parts.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 418, json: "{}")
        let error = await failure(parts)
        #expect(error == .invalidResponse("Gemini CLI answered with an unexpected status (HTTP 418)."))
    }

    @Test func tokenEndpointAnswerWithoutAnAccessTokenOrNotJSONIsInvalid() async {
        let withoutToken = bare()
        withoutToken.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 200, json: #"{"expires_in":3599}"#)
        let notJSON = bare()
        notJSON.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 200, json: "<html>")
        let missingError = await failure(withoutToken)
        let notJSONError = await failure(notJSON)
        #expect(missingError == .invalidResponse(GeminiCLIMessage.unreadable))
        #expect(notJSONError == .invalidResponse(GeminiCLIMessage.unreadable))
    }

    // MARK: Code Assist answers

    @Test func unauthorizedAfterAFreshRenewalIsSignInExpired() async {
        let parts = bare()
        GeminiCLIFixtures.routeAPI(in: parts, load: (401, ""))
        let error = await failure(parts)
        #expect(error == .needsAuthentication(GeminiCLIMessage.signInExpired))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [tokenURL, loadURL])
    }

    @Test func storedTokenRejectedIsRenewedOnceAndTheRetryedCallSucceeds() async throws {
        let parts = bare(oauth: validSession)
        let loadAnswers = GeminiCLIScriptedAnswers([HTTPResponse(status: 401), body(GeminiCLIFixtures.loadCodeAssist)])
        parts.http.on("POST", urlContaining: "v1internal:loadCodeAssist") { _ in loadAnswers.next() }
        GeminiCLIFixtures.routeAPI(in: parts)
        let reading = try await fetch(parts)
        #expect(reading.planName == "Google AI Pro")
        #expect(parts.http.requests.map { $0.url.absoluteString } == [loadURL, tokenURL, loadURL, quotaURL])
        let retried = parts.http.requests[2]
        #expect(retried.headers["Authorization"] == "Bearer \(GeminiCLIFixtures.renewedAccessToken)")
    }

    @Test func storedTokenRejectedAgainAfterTheRenewalIsSignInExpiredWithOneRenewal() async {
        let parts = bare(oauth: validSession)
        GeminiCLIFixtures.routeAPI(in: parts, load: (401, ""))
        let error = await failure(parts)
        #expect(error == .needsAuthentication(GeminiCLIMessage.signInExpired))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [loadURL, tokenURL, loadURL])
    }

    @Test func quotaRejectedAfterTheRenewalIsSignInExpired() async {
        let parts = bare(oauth: validSession)
        GeminiCLIFixtures.routeAPI(in: parts, quota: (401, ""))
        let error = await failure(parts)
        #expect(error == .needsAuthentication(GeminiCLIMessage.signInExpired))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [loadURL, quotaURL, tokenURL, quotaURL])
    }

    @Test func rejectedStoredTokenWithoutRefreshTokenIsSessionExpired() async {
        let oauth = validSession.replacingOccurrences(of: #","refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN""#, with: "")
        let parts = bare(oauth: oauth)
        GeminiCLIFixtures.routeAPI(in: parts, load: (401, ""))
        let error = await failure(parts)
        #expect(error == .needsAuthentication(GeminiCLIMessage.sessionExpired))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [loadURL])
    }

    @Test func loadCodeAssistForbiddenIsUnavailableWithTheLicenseSentence() async {
        let parts = bare()
        GeminiCLIFixtures.routeAPI(in: parts, load: (403, GeminiCLIFixtures.noLicense))
        let error = await failure(parts)
        #expect(error == .unavailable(GeminiCLIMessage.noLicense))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [tokenURL, loadURL])
    }

    @Test func quotaForbiddenIsUnavailableWithTheLicenseSentence() async {
        let parts = bare()
        GeminiCLIFixtures.routeAPI(in: parts, quota: (403, GeminiCLIFixtures.noLicense))
        let error = await failure(parts)
        #expect(error == .unavailable(GeminiCLIMessage.noLicense))
        #expect(parts.http.requests.map { $0.url.absoluteString } == [tokenURL, loadURL, quotaURL])
    }

    @Test func serverErrorsAreTemporarilyUnavailable() async {
        let loadFails = bare()
        GeminiCLIFixtures.routeAPI(in: loadFails, load: (500, ""))
        let quotaFails = bare()
        GeminiCLIFixtures.routeAPI(in: quotaFails, quota: (503, ""))
        let loadError = await failure(loadFails)
        let quotaError = await failure(quotaFails)
        #expect(loadError == .network(GeminiCLIMessage.temporarilyUnavailable))
        #expect(quotaError == .network(GeminiCLIMessage.temporarilyUnavailable))
    }

    @Test func rateLimitCarriesTheRetryAfterSecondsWhenGiven() async {
        let withHeader = bare()
        withHeader.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 200, json: GeminiCLIFixtures.tokenRefresh)
        withHeader.http.on("POST", urlContaining: "v1internal:loadCodeAssist", status: 429, json: "", headers: ["Retry-After": "120"])
        let withoutHeader = bare()
        withoutHeader.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 200, json: GeminiCLIFixtures.tokenRefresh)
        withoutHeader.http.on("POST", urlContaining: "v1internal:loadCodeAssist", status: 429, json: "")
        let headerError = await failure(withHeader)
        let plainError = await failure(withoutHeader)
        #expect(headerError == .rateLimited(retryAfter: 120))
        #expect(plainError == .rateLimited(retryAfter: nil))
    }

    @Test func unexpectedStatusNamesOnlyTheCode() async {
        let parts = bare()
        GeminiCLIFixtures.routeAPI(in: parts, load: (418, "teapot secret FAKE-GOOGLE-ACCESS-TOKEN"))
        let error = await failure(parts)
        #expect(error == .invalidResponse("Gemini CLI answered with an unexpected status (HTTP 418)."))
    }

    @Test func loadAnswerThatIsNotAJSONObjectIsInvalid() async {
        let array = bare()
        GeminiCLIFixtures.routeAPI(in: array, load: (200, "[]"))
        let text = bare()
        GeminiCLIFixtures.routeAPI(in: text, load: (200, "not json"))
        let arrayError = await failure(array)
        let textError = await failure(text)
        #expect(arrayError == .invalidResponse(GeminiCLIMessage.unreadable))
        #expect(textError == .invalidResponse(GeminiCLIMessage.unreadable))
    }

    @Test func quotaAnswerThatIsNotAJSONObjectIsInvalid() async {
        let parts = bare()
        GeminiCLIFixtures.routeAPI(in: parts, quota: (200, "[1,2]"))
        let error = await failure(parts)
        #expect(error == .invalidResponse(GeminiCLIMessage.unreadable))
    }

    @Test func quotaWithoutUsableBucketsHasNoQuota() async {
        let empty = bare()
        GeminiCLIFixtures.routeAPI(in: empty, quota: (200, "{}"))
        let unusable = bare()
        GeminiCLIFixtures.routeAPI(in: unusable, quota: (200, #"{"buckets":[{"remainingFraction":0.5}]}"#))
        let emptyError = await failure(empty)
        let unusableError = await failure(unusable)
        #expect(emptyError == .unavailable(GeminiCLIMessage.noQuota))
        #expect(unusableError == .unavailable(GeminiCLIMessage.noQuota))
    }

    @Test func transportFailuresPassThroughUnchanged() async {
        let parts = bare()
        parts.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: 200, json: GeminiCLIFixtures.tokenRefresh)
        // No route for the Code Assist call: the fake transport fails the way a dropped connection would.
        let error = await failure(parts)
        #expect(error == .network("No fake route for this request."))
    }

    @Test func cancellationIsNotReportedAsAProviderFailure() async {
        let parts = bare()
        let environment = ProviderEnvironment(
            http: GeminiCLICancelledHTTPClient(),
            files: parts.files,
            keychain: parts.keychain,
            processes: parts.processes,
            homeDirectory: TestEnvironment.home,
            now: { parts.clock.now }
        )
        do {
            _ = try await provider.fetchUsage(for: GeminiCLIFixtures.account(), in: environment)
            Issue.record("fetchUsage returned a reading after the task was cancelled.")
        } catch is CancellationError {
            // The caller’s cancellation is passed on, so the engine does not record it as a failed refresh.
        } catch {
            Issue.record("A cancelled fetch threw \(error) instead of CancellationError.")
        }
    }
}
