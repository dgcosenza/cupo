import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Detection: an offline check of `auth.json` in the default Grok home. It reads no content and runs nothing.
@Suite struct GrokBuildDetectTests {
    @Test func aPresentCredentialsFileIsDetected() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        let result = await GrokBuildProvider().detect(in: rig.environment)
        #expect(result == .found("Signed in — credentials found in ~/.grok."))
    }

    @Test func aMissingCredentialsFileIsNotDetected() async {
        let rig = GrokBuildRig()
        let result = await GrokBuildProvider().detect(in: rig.environment)
        #expect(result == .notFound("Grok Build is not signed in on this Mac."))
    }

    @Test func aFileThatCannotBeParsedIsStillDetected() async {
        // Detection only asks whether the file exists, so its content does not matter here.
        let rig = GrokBuildRig()
        rig.write("auth.json", "not json")
        let result = await GrokBuildProvider().detect(in: rig.environment)
        #expect(result.isDetected)
    }

    @Test func detectReadsNoContentSendsNothingAndRunsNothing() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        _ = await GrokBuildProvider().detect(in: rig.environment)
        #expect(rig.reads.calls.allSatisfy { $0.hasPrefix("exists ") })
        #expect(rig.reads.calls == ["exists /Users/tester/.grok/auth.json"])
        #expect(rig.parts.http.requests.isEmpty)
        #expect(rig.runs.runs.isEmpty)
    }

    @Test func aFileInAnotherHomeDoesNotCount() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth, in: URL(fileURLWithPath: "/Volumes/Backup/grok"))
        let result = await GrokBuildProvider().detect(in: rig.environment)
        #expect(!result.isDetected)
    }
}
