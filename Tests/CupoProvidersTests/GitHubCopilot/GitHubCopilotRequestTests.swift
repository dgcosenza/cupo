import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The one request of the reading and the mapping of its status codes, transport failures and bodies.
@Suite struct GitHubCopilotRequestTests {
    private let signInHint = "Install the GitHub CLI and run `gh auth login`."
    private let noAccess = "This GitHub account has no Copilot access."
    private let unreadable = "GitHub sent a response Cupo could not read."
    private let account = AgentAccount(name: "GitHub Copilot", provider: .gitHubCopilot)

    /// A rig whose CLI is signed in and whose API answers with `status`, `body` and `headers`.
    private func answering(status: Int, body: String = "{}", headers: [String: String] = [:]) -> GitHubCopilotRig {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.answerUsage(status: status, body: body, headers: headers)
        return rig
    }

    /// The provider error that a fetch throws in `rig`, or `nil` when it returns a reading.
    private func failure(_ rig: GitHubCopilotRig) async -> ProviderError? {
        do {
            _ = try await GitHubCopilotProvider().fetchUsage(for: account, in: rig.environment)
            return nil
        } catch {
            return error as? ProviderError
        }
    }

    /// The provider error of a fetch against a usage answer of `status`, `body` and `headers`.
    private func failure(status: Int, body: String = "{}", headers: [String: String] = [:]) async -> ProviderError? {
        await failure(answering(status: status, body: body, headers: headers))
    }

    @Test func theRequestIsAGETOfTheAllowancesWithTheTokenAndTheCommonHeaders() async throws {
        let rig = answering(status: 200, body: GitHubCopilotFixtures.userFree)
        _ = try await GitHubCopilotProvider().fetchUsage(for: account, in: rig.environment)
        let request = try #require(rig.parts.http.requests.first)
        #expect(rig.parts.http.requests.count == 1)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.github.com/copilot_internal/user")
        #expect(request.body == nil)
        #expect(request.headers == [
            "Authorization": "token " + GitHubCopilotFixtures.authToken,
            "Accept": "application/json",
            "User-Agent": rig.environment.userAgent,
        ])
    }

    @Test func aRejectedSignInIsNeedsAuthentication() async {
        let error = await failure(status: 401)
        #expect(error == .needsAuthentication(signInHint))
    }

    @Test func anAccountWithoutCopilotAccessIsUnavailableWhetherGitHubAnswers403Or404() async {
        let forbidden = await failure(status: 403, body: GitHubCopilotFixtures.noAccess)
        let missing = await failure(status: 404, body: GitHubCopilotFixtures.noAccess)
        #expect(forbidden == .unavailable(noAccess))
        #expect(missing == .unavailable(noAccess))
    }

    @Test func aRateLimitKeepsTheDelayTheServerAsksFor() async {
        let error = await failure(status: 429, headers: ["Retry-After": "120"])
        #expect(error == .rateLimited(retryAfter: 120))
    }

    @Test func aRateLimitWithoutADelayHasNoDelay() async {
        let error = await failure(status: 429)
        #expect(error == .rateLimited(retryAfter: nil))
    }

    @Test func aDelayLongerThanAWeekIsIgnored() async {
        let error = await failure(status: 429, headers: ["Retry-After": "1000000000"])
        #expect(error == .rateLimited(retryAfter: nil))
    }

    @Test func aDelayThatIsNotANumberIsIgnored() async {
        let error = await failure(status: 429, headers: ["Retry-After": "soon"])
        #expect(error == .rateLimited(retryAfter: nil))
    }

    @Test func aServerErrorIsTemporarilyUnavailable() async {
        let error = await failure(status: 503)
        #expect(error == .network("GitHub Copilot is temporarily unavailable."))
    }

    @Test func anyOtherStatusIsAnUnexpectedAnswer() async {
        let error = await failure(status: 418)
        #expect(error == .invalidResponse("GitHub answered with an unexpected status (HTTP 418)."))
    }

    @Test func anOtherTransportErrorBecomesAConnectionFailure() async {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.parts.http.on("GET", urlContaining: "api.github.com/copilot_internal/user") { _ in
            throw OfflineFailure()
        }
        let error = await failure(rig)
        #expect(error == .network("The connection failed."))
    }

    @Test func aTransportErrorOfTheClientPassesThroughUnchanged() async {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.parts.http.on("GET", urlContaining: "api.github.com/copilot_internal/user") { _ in
            throw ProviderError.network("The server did not answer.")
        }
        let error = await failure(rig)
        #expect(error == .network("The server did not answer."))
    }

    @Test func aCancelledRequestIsRethrownUnchanged() async {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.parts.http.on("GET", urlContaining: "api.github.com/copilot_internal/user") { _ in
            throw CancellationError()
        }
        var rethrown: (any Error)?
        do {
            _ = try await GitHubCopilotProvider().fetchUsage(for: account, in: rig.environment)
        } catch {
            rethrown = error
        }
        let isCancellation = rethrown is CancellationError
        #expect(isCancellation)
    }

    @Test func aBodyThatIsNotJSONIsUnreadableWithTheGitHubSentence() async {
        let error = await failure(status: 200, body: "<html>Unavailable</html>")
        #expect(error == .invalidResponse(unreadable))
    }
}

/// A transport failure that is not a `ProviderError`, which the client must turn into a connection failure.
private struct OfflineFailure: Error {}
