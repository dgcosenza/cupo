import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Detection of OpenCode on this Mac, and the public initialiser.
@Suite struct OpenCodeDetectTests {
    @Test func theDatabaseInItsDefaultPlaceIsFound() async {
        let rig = OpenCodeRig()
        rig.addDatabase()
        let result = await rig.provider.detect(in: rig.environment)
        #expect(result.isDetected)
        #expect(result.summary == "OpenCode’s database was found on this Mac.")
    }

    @Test func withoutTheDatabaseOpenCodeIsNotFound() async {
        let rig = OpenCodeRig()
        let result = await rig.provider.detect(in: rig.environment)
        #expect(!result.isDetected)
        #expect(result.summary == "OpenCode has not stored any sessions on this Mac.")
    }

    @Test func detectionReadsNoTableAndRunsNoTool() async {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.answerQueries(OpenCodeFixtures.usageRow)
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        _ = await rig.provider.detect(in: rig.environment)
        #expect(rig.runs.runs.isEmpty)
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func thePublicInitialiserStillCreatesTheProvider() {
        #expect(OpenCodeProvider().kind == .openCode)
    }
}
