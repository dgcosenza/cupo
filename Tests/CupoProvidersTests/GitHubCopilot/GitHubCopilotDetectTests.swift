import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The offline check that finds the GitHub CLI, the kind of the provider, and its place in the registry of the app.
@Suite struct GitHubCopilotDetectTests {
    @Test func aLocatedCLIIsDetectedWithItsSentence() async {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        let result = await GitHubCopilotProvider().detect(in: rig.environment)
        #expect(result == .found("The GitHub CLI is installed. Cupo asks it for your sign-in when it reads Copilot."))
    }

    @Test func aMissingCLIIsNotDetectedWithItsSentence() async {
        let rig = GitHubCopilotRig()
        let result = await GitHubCopilotProvider().detect(in: rig.environment)
        #expect(result == .notFound("The GitHub CLI is not installed on this Mac."))
        #expect(result.isDetected == false)
    }

    @Test func detectionRunsNothingAndRequestsNothing() async {
        let rig = GitHubCopilotRig()
        rig.installCLI()
        rig.answerUsage(body: GitHubCopilotFixtures.userFree)
        _ = await GitHubCopilotProvider().detect(in: rig.environment)
        #expect(rig.parts.processes.invocations.isEmpty)
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func theProviderReportsItsKind() {
        #expect(GitHubCopilotProvider().kind == .gitHubCopilot)
    }

    @Test func theLiveRegistryReadsGitHubCopilot() {
        #expect(LiveProviders.registry().provider(for: .gitHubCopilot)?.kind == .gitHubCopilot)
    }
}
