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

    /// An allow-list, not a block-list: an exported secret or a loader hook reaches no helper, whatever its name.
    @Test func onlyAllowListedVariablesArePassedToChildren() {
        let inherited = [
            "HOME": "/Users/tester",
            "PATH": "/usr/bin:/bin",
            "LANG": "en_US.UTF-8",
            "OPENAI_API_KEY": "fake-key",
            "GH_TOKEN": "fake-token",
            "ANTHROPIC_API_KEY": "fake-key",
            "DYLD_INSERT_LIBRARIES": "/tmp/fake.dylib",
            "BASH_ENV": "/tmp/fake.sh",
            "NODE_OPTIONS": "--require /tmp/fake.js",
            "CODEX_HOME": "/Users/tester/second-codex",
            "OLDPWD": "/Users/tester/Downloads",
        ]
        let environment = ChildProcess.childEnvironment(inheriting: inherited, home: home)
        let expected = Set(["HOME", "PATH", "LANG", "PWD", "NO_COLOR", "TERM"])
        #expect(Set(environment.keys) == expected)
        for key in ["OPENAI_API_KEY", "GH_TOKEN", "ANTHROPIC_API_KEY", "DYLD_INSERT_LIBRARIES",
                    "BASH_ENV", "NODE_OPTIONS", "CODEX_HOME", "OLDPWD"] {
            #expect(environment[key] == nil)
        }
        #expect(environment["HOME"] == "/Users/tester")
        #expect(environment["PWD"] == "/")
    }
}
