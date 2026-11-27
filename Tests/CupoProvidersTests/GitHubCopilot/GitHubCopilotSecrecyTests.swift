import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The token of the GitHub CLI stays inside one request: it is in no reading, detection, error or URL, and in no header
/// but the authorization one.
@Suite struct GitHubCopilotSecrecyTests {
    private let token = GitHubCopilotFixtures.authToken
    private let account = AgentAccount(name: "GitHub Copilot", provider: .gitHubCopilot)

    /// The error that a fetch throws in `rig`, or `nil` when it returns a reading.
    private func thrown(_ rig: GitHubCopilotRig) async -> (any Error)? {
        do {
            _ = try await GitHubCopilotProvider().fetchUsage(for: account, in: rig.environment)
            return nil
        } catch {
            return error
        }
    }

    /// The texts an error exposes: its full description and, for a provider error, its sentence.
    private func texts(of error: (any Error)?) -> [String] {
        guard let error else {
            return []
        }
        var result = [String(describing: error)]
        if let providerError = error as? ProviderError {
            result.append(providerError.message)
        }
        return result
    }

    @Test func theTokenIsNotInTheReading() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.answerUsage(body: GitHubCopilotFixtures.userFree)
        let reading = try await GitHubCopilotProvider().fetchUsage(for: account, in: rig.environment)
        #expect(!String(describing: reading).contains(token))
    }

    @Test func theTokenIsNotInTheDetectionSummary() async {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        let detection = await GitHubCopilotProvider().detect(in: rig.environment)
        #expect(!detection.summary.contains(token))
    }

    @Test func theProviderHoldsNoStoredProperty() {
        let labels = Mirror(reflecting: GitHubCopilotProvider()).children.compactMap(\.label)
        #expect(labels == ["kind"])
    }

    @Test func theTokenIsNotInAnErrorWhenTheCommandFailsWhileHoldingIt() async {
        let rig = GitHubCopilotRig()
        rig.installCLI(printing: token + "\n", exitCode: 1)
        let error = await thrown(rig)
        #expect(error as? ProviderError == .needsAuthentication("Install the GitHub CLI and run `gh auth login`."))
        #expect(texts(of: error).allSatisfy { !$0.contains(token) })
    }

    @Test func theTokenIsNotInAnErrorWhenGitHubEchoesIt() async {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.answerUsage(status: 401, body: #"{"message":"Bad credentials for \#(token)"}"#)
        let rejected = await thrown(rig)
        #expect(texts(of: rejected).allSatisfy { !$0.contains(token) })

        let failing = GitHubCopilotRig()
        failing.installCLI()
        failing.answerUsage(status: 500, body: #"{"message":"Failure while using \#(token)"}"#)
        let serverError = await thrown(failing)
        #expect(texts(of: serverError).allSatisfy { !$0.contains(token) })
    }

    @Test func theTokenIsNotInAnUnreadableAnswer() async {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.answerUsage(body: "not JSON \(token)")
        let error = await thrown(rig)
        #expect(error as? ProviderError == .invalidResponse("GitHub sent a response Cupo could not read."))
        #expect(texts(of: error).allSatisfy { !$0.contains(token) })
    }

    @Test func theTokenIsNotSentAsAPartOfTheURL() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.answerUsage(body: GitHubCopilotFixtures.userFree)
        _ = try await GitHubCopilotProvider().fetchUsage(for: account, in: rig.environment)
        let request = try #require(rig.parts.http.requests.first)
        #expect(!request.url.absoluteString.contains(token))
    }

    @Test func theTokenTravelsOnlyInTheAuthorizationHeader() async throws {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.answerUsage(body: GitHubCopilotFixtures.userFree)
        _ = try await GitHubCopilotProvider().fetchUsage(for: account, in: rig.environment)
        let request = try #require(rig.parts.http.requests.first)
        #expect(request.headers["Authorization"] == "token " + token)
        let others = request.headers.filter { $0.key != "Authorization" }.values
        #expect(others.allSatisfy { !$0.contains(token) })
        #expect(request.body == nil)
    }
}
