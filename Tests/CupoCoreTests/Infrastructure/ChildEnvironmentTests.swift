import Foundation
import Testing
@testable import CupoCore

/// The environment a child process receives from the app: the tool search path and plain output, and nothing that
/// would steer a tool to another profile.
@Suite struct ChildEnvironmentTests {
    private let home = URL(fileURLWithPath: "/Users/tester")

    @Test func anInheritedCodexHomeIsNotPassedOn() {
        // The Codex CLI chooses its profile from CODEX_HOME. A value inherited from the app’s own environment would let
        // the default profile’s run answer for another profile, so it is dropped. A second profile sets its own home on
        // the command line, which overrides nothing here.
        let environment = ChildProcess.childEnvironment(
            inheriting: ["CODEX_HOME": "/Users/tester/second-codex", "HOME": "/Users/tester", "PATH": "/usr/bin:/bin"],
            home: home
        )
        #expect(environment["CODEX_HOME"] == nil)
        #expect(environment["HOME"] == "/Users/tester")
    }

    @Test func theToolSearchPathAndPlainOutputAreSetAsBefore() {
        let environment = ChildProcess.childEnvironment(
            inheriting: ["PATH": "/usr/bin:/bin", "NO_COLOR": "0", "TERM": "xterm-256color", "LANG": "en_US.UTF-8"],
            home: home
        )
        #expect(environment["NO_COLOR"] == "1")
        #expect(environment["TERM"] == "dumb")
        #expect(environment["LANG"] == "en_US.UTF-8")
        let path = environment["PATH"] ?? ""
        #expect(path.hasPrefix("/opt/homebrew/bin:/usr/local/bin:"))
        #expect(path.hasSuffix(":/usr/bin:/bin"))
    }

    @Test func everyChildSeesRootAsItsWorkingDirectoryAndNoPreviousOne() {
        // Children start in `/`, so the inherited working-directory variables would describe another directory.
        let environment = ChildProcess.childEnvironment(
            inheriting: ["PWD": "/Users/tester/Downloads", "OLDPWD": "/Users/tester/Documents", "PATH": "/usr/bin:/bin"],
            home: home
        )
        #expect(environment["PWD"] == "/")
        #expect(environment["OLDPWD"] == nil)
    }
}
