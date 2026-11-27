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

    @Test func proxyAndTLSVariablesArePassedThrough() {
        let inherited = [
            "HTTP_PROXY": "http://proxy.example:8080",
            "HTTPS_PROXY": "http://proxy.example:8443",
            "NO_PROXY": "localhost,127.0.0.1",
            "ALL_PROXY": "socks5://proxy.example:1080",
            "http_proxy": "http://lower.example:8080",
            "https_proxy": "http://lower.example:8443",
            "no_proxy": "localhost",
            "all_proxy": "socks5://lower.example:1080",
            "SSL_CERT_FILE": "/etc/ssl/cert.pem",
            "SSL_CERT_DIR": "/etc/ssl/certs",
            "NODE_EXTRA_CA_CERTS": "/etc/ssl/node-ca.pem",
        ]
        let environment = ChildProcess.childEnvironment(inheriting: inherited, home: home)
        for (key, value) in inherited {
            #expect(environment[key] == value)
        }
    }

    @Test func xdgAndClaudeConfigVariablesArePassedThrough() {
        let inherited = [
            "XDG_CONFIG_HOME": "/Users/tester/.config",
            "XDG_DATA_HOME": "/Users/tester/.local/share",
            "XDG_CACHE_HOME": "/Users/tester/.cache",
            "XDG_STATE_HOME": "/Users/tester/.local/state",
            "CLAUDE_CONFIG_DIR": "/Users/tester/.claude-config",
        ]
        let environment = ChildProcess.childEnvironment(inheriting: inherited, home: home)
        for (key, value) in inherited {
            #expect(environment[key] == value)
        }
    }

    @Test func localeVariablesArePassedThroughButTERMIsNotInherited() {
        let inherited = [
            "LANG": "en_US.UTF-8",
            "LC_ALL": "en_US.UTF-8",
            "LC_CTYPE": "en_US.UTF-8",
            "LC_MESSAGES": "C",
            "LC_NUMERIC": "en_US.UTF-8",
            "TERM": "xterm-256color",
        ]
        let environment = ChildProcess.childEnvironment(inheriting: inherited, home: home)
        #expect(environment["LANG"] == "en_US.UTF-8")
        #expect(environment["LC_ALL"] == "en_US.UTF-8")
        #expect(environment["LC_CTYPE"] == "en_US.UTF-8")
        #expect(environment["LC_MESSAGES"] == "C")
        #expect(environment["LC_NUMERIC"] == "en_US.UTF-8")
        #expect(environment["TERM"] == "dumb")
        #expect(environment["NO_COLOR"] == "1")
    }

    @Test func secretsAndDynamicLoaderVariablesStayExcluded() {
        let inherited = [
            "HOME": "/Users/tester",
            "PATH": "/usr/bin:/bin",
            "CODEX_HOME": "/Users/tester/.codex-alt",
            "DYLD_INSERT_LIBRARIES": "/tmp/inject.dylib",
            "DYLD_LIBRARY_PATH": "/tmp/lib",
            "DYLD_FRAMEWORK_PATH": "/tmp/frameworks",
            "OPENAI_API_KEY": "fake-key",
            "ANTHROPIC_API_KEY": "fake-key",
            "GITHUB_TOKEN": "fake-token",
            "MY_SERVICE_TOKEN": "fake-token",
            "AWS_SECRET_ACCESS_KEY": "fake-secret",
            "DATABASE_PASSWORD_KEY": "fake-key",
            "SOME_SECRET": "fake-secret",
        ]
        let environment = ChildProcess.childEnvironment(inheriting: inherited, home: home)
        let excluded = [
            "CODEX_HOME", "DYLD_INSERT_LIBRARIES", "DYLD_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH",
            "OPENAI_API_KEY", "ANTHROPIC_API_KEY", "GITHUB_TOKEN", "MY_SERVICE_TOKEN",
            "AWS_SECRET_ACCESS_KEY", "DATABASE_PASSWORD_KEY", "SOME_SECRET",
        ]
        for key in excluded {
            #expect(environment[key] == nil)
        }
        #expect(environment["NO_COLOR"] == "1")
        #expect(environment["TERM"] == "dumb")
    }
}
