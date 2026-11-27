import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The offline detection check: it looks for the sign-in file and nothing else.
@Suite struct GeminiCLIDetectTests {
    private let provider = GeminiCLIProvider()

    @Test func foundWhenTheSignInFileExists() async {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts)
        let result = await provider.detect(in: parts.environment)
        #expect(result == .found(GeminiCLIMessage.detected))
        #expect(result.isDetected)
    }

    @Test func notFoundWithoutTheSignInFile() async {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installCLI(in: parts)
        let result = await provider.detect(in: parts.environment)
        #expect(result == .notFound(GeminiCLIMessage.notSignedIn))
        #expect(!result.isDetected)
    }

    @Test func foundWithoutTheCLIBecauseOnlyTheSignInFileIsChecked() async {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts)
        let result = await provider.detect(in: parts.environment)
        #expect(result.isDetected)
    }

    @Test func detectionMakesNoRequestAndLaunchesNothing() async {
        let parts = TestEnvironment.make()
        GeminiCLIFixtures.installSignIn(in: parts)
        GeminiCLIFixtures.installCLI(in: parts)
        GeminiCLIFixtures.routeAPI(in: parts)
        _ = await provider.detect(in: parts.environment)
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
    }
}
