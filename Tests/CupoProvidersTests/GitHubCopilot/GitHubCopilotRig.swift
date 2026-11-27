import Foundation
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The fakes of the GitHub Copilot tests: a GitHub CLI installed at a fixed path, the GitHub API answering from a
/// fixture, and a process runner that also keeps the timeout of every command, which the shared fake does not keep.
struct GitHubCopilotRig {
    /// Where the fake GitHub CLI is installed.
    static let cliURL = URL(fileURLWithPath: "/opt/homebrew/bin/gh")

    /// The shared fakes: HTTP, files, keychain, the clock and the processes.
    let parts: TestParts
    /// The runner the provider sees: it forwards to `parts.processes` and records each timeout.
    let runner: TimeoutRecordingRunner

    /// Fakes with nothing installed and nothing answering.
    init(now: Date = TestEnvironment.referenceNow) {
        parts = TestEnvironment.make(now: now)
        runner = TimeoutRecordingRunner(parts.processes)
    }

    /// The environment over the fakes, with the recording runner in place of the shared one.
    var environment: ProviderEnvironment {
        let clock = parts.clock
        return ProviderEnvironment(
            http: parts.http,
            files: parts.files,
            keychain: parts.keychain,
            processes: runner,
            homeDirectory: TestEnvironment.home,
            now: { clock.now }
        )
    }

    /// Installs the GitHub CLI at `cliURL`, so that `gh auth token` prints `output` and exits with `exitCode`.
    func installCLI(printing output: String = GitHubCopilotFixtures.authToken + "\n", exitCode: Int32 = 0) {
        parts.processes.setTool("gh", at: Self.cliURL)
        parts.processes.onRun(tool: "gh") { _, _ in
            ProcessOutput(exitCode: exitCode, stdout: Data(output.utf8))
        }
    }

    /// Answers every request to the allowances endpoint with `status`, `body` and `headers`.
    func answerUsage(status: Int = 200, body: String, headers: [String: String] = [:]) {
        parts.http.on("GET", urlContaining: "api.github.com/copilot_internal/user", status: status, json: body, headers: headers)
    }
}

/// Forwards every call to a fake runner and keeps the timeout of each `run` call, so that a test can check the limit.
final class TimeoutRecordingRunner: ProcessRunner, @unchecked Sendable {
    private let base: FakeProcessRunner
    private let lock = NSLock()
    private var limits: [TimeInterval] = []

    /// Wraps `base`, which keeps the calls and answers them.
    init(_ base: FakeProcessRunner) {
        self.base = base
    }

    /// The timeout of every `run` call so far, in order.
    var timeouts: [TimeInterval] {
        lock.withLock { limits }
    }

    /// The tool `base` locates.
    func locate(_ tool: String) -> URL? {
        base.locate(tool)
    }

    /// Records the timeout, then runs the call on `base`.
    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        lock.withLock { limits.append(timeout) }
        return try await base.run(executable: executable, arguments: arguments, stdin: stdin, timeout: timeout)
    }

    /// Runs the conversation on `base`. The provider never holds one, so this only satisfies the protocol.
    func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        try await base.converse(executable: executable, arguments: arguments, stdinLines: stdinLines,
                                timeout: timeout, isComplete: isComplete)
    }
}
