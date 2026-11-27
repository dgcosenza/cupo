import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The request, status mapping and transport handling of the SiliconFlow provider.
@Suite struct SiliconFlowRequestTests {
    private let account = AgentAccount(name: "SiliconFlow", provider: .siliconFlow)

    private func answering(status: Int, body: String = SiliconFlowFixtures.userInfo, headers: [String: String] = [:]) -> SiliconFlowRig {
        let rig = SiliconFlowRig()
        rig.installKey()
        rig.answerUserInfo(status: status, body: body, headers: headers)
        return rig
    }

    private func failure(_ rig: SiliconFlowRig) async -> ProviderError? {
        do {
            _ = try await SiliconFlowProvider().fetchUsage(for: account, in: rig.environment)
            return nil
        } catch {
            return error as? ProviderError
        }
    }

    private func failure(status: Int, body: String = SiliconFlowFixtures.userInfo, headers: [String: String] = [:]) async -> ProviderError? {
        await failure(answering(status: status, body: body, headers: headers))
    }

    @Test func theRequestIsAGetWithBearerKeyAndCommonHeaders() async throws {
        let rig = answering(status: 200)
        _ = try await SiliconFlowProvider().fetchUsage(for: account, in: rig.environment)
        let request = try #require(rig.parts.http.requests.first)
        #expect(rig.parts.http.requests.count == 1)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://api.siliconflow.com/v1/user/info")
        #expect(request.body == nil)
        #expect(request.headers["Authorization"] == "Bearer \(SiliconFlowRig.apiKey)")
        #expect(request.headers["Accept"] == "application/json")
        #expect(request.headers["User-Agent"] == rig.environment.userAgent)
    }

    @Test func aMissingKeyIsNeedsSetup() async {
        let rig = SiliconFlowRig()
        rig.answerUserInfo()
        let error = await failure(rig)
        #expect(error == .notInstalled("SiliconFlow is not set up. Add a SiliconFlow API key to the macOS keychain."))
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func aRejectedKeyIsNeedsSignIn() async {
        let error = await failure(status: 401)
        #expect(error == .needsAuthentication("SiliconFlow rejected the API key. Check the key in the macOS keychain."))
    }

    @Test func aForbiddenResponseIsUnavailable() async {
        let error = await failure(status: 403)
        #expect(error == .unavailable("SiliconFlow account information is not available for this account."))
    }

    @Test func aRateLimitHonoursRetryAfter() async {
        let error = await failure(status: 429, headers: ["Retry-After": "60"])
        #expect(error == .rateLimited(retryAfter: 60))
    }

    @Test func aServerErrorIsTemporarilyUnavailable() async {
        let error = await failure(status: 503)
        #expect(error == .network("SiliconFlow is temporarily unavailable."))
    }

    @Test func anUnexpectedStatusIsInvalidResponse() async {
        let error = await failure(status: 418)
        #expect(error == .invalidResponse("SiliconFlow answered with an unexpected status (HTTP 418)."))
    }

    @Test func aNonJSONBodyIsUnreadable() async {
        let error = await failure(status: 200, body: "<html>nope</html>")
        #expect(error == .invalidResponse("SiliconFlow sent a response Cupo could not read."))
    }

    @Test func aTransportErrorBecomesAConnectionFailure() async {
        let rig = SiliconFlowRig()
        rig.installKey()
        rig.parts.http.on("GET", urlContaining: "api.siliconflow.com/v1/user/info") { _ in
            throw OfflineFailure()
        }
        let error = await failure(rig)
        #expect(error == .network("The connection failed."))
    }

    @Test func aCancelledRequestIsRethrownUnchanged() async {
        let rig = SiliconFlowRig()
        rig.installKey()
        rig.parts.http.on("GET", urlContaining: "api.siliconflow.com/v1/user/info") { _ in
            throw CancellationError()
        }
        var rethrown: (any Error)?
        do {
            _ = try await SiliconFlowProvider().fetchUsage(for: account, in: rig.environment)
        } catch {
            rethrown = error
        }
        #expect(rethrown is CancellationError)
    }
}

private struct OfflineFailure: Error {}
