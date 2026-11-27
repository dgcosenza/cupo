import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The request, status mapping and transport handling of the Moonshot provider.
@Suite struct MoonshotRequestTests {
    private let account = AgentAccount(name: "Moonshot", provider: .moonshot)

    private func answering(status: Int, body: String = MoonshotFixtures.balance, headers: [String: String] = [:]) -> MoonshotRig {
        let rig = MoonshotRig()
        rig.installKey()
        rig.answerBalance(status: status, body: body, headers: headers)
        return rig
    }

    private func failure(_ rig: MoonshotRig) async -> ProviderError? {
        do {
            _ = try await MoonshotProvider().fetchUsage(for: account, in: rig.environment)
            return nil
        } catch {
            return error as? ProviderError
        }
    }

    private func failure(status: Int, body: String = MoonshotFixtures.balance, headers: [String: String] = [:]) async -> ProviderError? {
        await failure(answering(status: status, body: body, headers: headers))
    }

    @Test func theRequestIsAGetWithBearerKeyAndCommonHeaders() async throws {
        let rig = answering(status: 200)
        _ = try await MoonshotProvider().fetchUsage(for: account, in: rig.environment)
        let request = try #require(rig.parts.http.requests.first)
        #expect(rig.parts.http.requests.count == 1)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.moonshot.ai/v1/users/me/balance")
        #expect(request.body == nil)
        #expect(request.headers["Authorization"] == "Bearer \(MoonshotRig.apiKey)")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["User-Agent"] == rig.environment.userAgent)
    }

    @Test func aMissingKeyIsNeedsSetup() async {
        let rig = MoonshotRig()
        rig.answerBalance()
        let error = await failure(rig)
        #expect(error == .notInstalled("Moonshot is not set up. Add a Moonshot API key to the macOS keychain."))
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func aRejectedKeyIsNeedsSignIn() async {
        let error = await failure(status: 401)
        #expect(error == .needsAuthentication("Moonshot rejected the API key. Check the key in the macOS keychain."))
    }

    @Test func aForbiddenResponseIsUnavailable() async {
        let error = await failure(status: 403)
        #expect(error == .unavailable("Moonshot balance is not available for this account."))
    }

    @Test func aRateLimitHonoursRetryAfter() async {
        let error = await failure(status: 429, headers: ["Retry-After": "120"])
        #expect(error == .rateLimited(retryAfter: 120))
    }

    @Test func aRateLimitWithoutDelayHasNoDelay() async {
        let error = await failure(status: 429)
        #expect(error == .rateLimited(retryAfter: nil))
    }

    @Test func aServerErrorIsTemporarilyUnavailable() async {
        let error = await failure(status: 503)
        #expect(error == .network("Moonshot is temporarily unavailable."))
    }

    @Test func anUnexpectedStatusIsInvalidResponse() async {
        let error = await failure(status: 418)
        #expect(error == .invalidResponse("Moonshot answered with an unexpected status (HTTP 418)."))
    }

    @Test func aNonJSONBodyIsUnreadable() async {
        let error = await failure(status: 200, body: "<html>nope</html>")
        #expect(error == .invalidResponse("Moonshot sent a response Cupo could not read."))
    }

    @Test func aTransportErrorBecomesAConnectionFailure() async {
        let rig = MoonshotRig()
        rig.installKey()
        rig.parts.http.on("GET", urlContaining: "api.moonshot.ai/v1/users/me/balance") { _ in
            throw OfflineFailure()
        }
        let error = await failure(rig)
        #expect(error == .network("The connection failed."))
    }

    @Test func aCancelledRequestIsRethrownUnchanged() async {
        let rig = MoonshotRig()
        rig.installKey()
        rig.parts.http.on("GET", urlContaining: "api.moonshot.ai/v1/users/me/balance") { _ in
            throw CancellationError()
        }
        var rethrown: (any Error)?
        do {
            _ = try await MoonshotProvider().fetchUsage(for: account, in: rig.environment)
        } catch {
            rethrown = error
        }
        #expect(rethrown is CancellationError)
    }
}

private struct OfflineFailure: Error {}
