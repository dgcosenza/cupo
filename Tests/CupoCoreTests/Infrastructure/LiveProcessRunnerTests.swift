import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// Runs real system tools (`/bin/echo`, `/bin/cat`, `/bin/sh`, `/bin/sleep`), confined as the app confines them, for the
/// fake home folder of the tests, so that no test reads the real one. Serialized because the descriptor and process-state
/// checks would see each other’s children otherwise.
@Suite(.serialized) struct LiveProcessRunnerTests {
    private let runner = LiveProcessRunner(home: TestEnvironment.home)
    private let echo = URL(fileURLWithPath: "/bin/echo")
    private let shell = URL(fileURLWithPath: "/bin/sh")
    private let cat = URL(fileURLWithPath: "/bin/cat")
    /// The timeout of a call whose child must start and print or write before the timeout fires. It only bounds the test: a
    /// sandboxed shell on a loaded machine can take seconds to run its first command, and no assertion depends on elapsed time.
    private let startupAllowance: TimeInterval = 10

    private struct ChildNeverReportedItsPID: Error {}

    /// A fresh directory under the system temporary folder. Never the home directory.
    private func makeScratchDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-c1-proc-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Polls until the child has written its process ID to `file`.
    private func waitForPID(in file: URL) async throws -> Int32 {
        for _ in 0..<250 {
            if let text = try? String(contentsOf: file, encoding: .utf8),
               let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return pid
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw ChildNeverReportedItsPID()
    }

    /// `true` once the process is gone. A zombie still answers `kill(pid, 0)`, so this also shows the child was reaped.
    private func processIsGone(_ pid: Int32) -> Bool {
        let result = kill(pid, 0)
        let code = errno
        return result == -1 && code == ESRCH
    }

    /// Descriptors this process holds, as listed by `/dev/fd`.
    private func openDescriptorCount() -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd"))?.count ?? -1
    }

    private func expectNotInstalled(_ url: URL, name: String) async {
        do {
            _ = try await runner.run(executable: url, arguments: [], stdin: nil, timeout: 5)
            Issue.record("run started \(name), which does not exist")
        } catch let error as ProviderError {
            #expect(error == .notInstalled("\(name) is not installed or could not be started."))
        } catch {
            Issue.record("Unexpected error for \(name): \(error)")
        }
    }

    @Test func locateReturnsOnlyExecutableAbsolutePaths() {
        #expect(runner.locate("/bin/echo") == echo)
        #expect(runner.locate("/etc/hosts") == nil)
        #expect(runner.locate("/nonexistent/cupo-tool") == nil)
        #expect(runner.locate("/bin") == nil)
    }

    @Test func locateSearchesTheInstallDirectoriesByName() {
        let found = runner.locate("sh")
        #expect(found?.lastPathComponent == "sh")
        #expect(found.map { FileManager.default.isExecutableFile(atPath: $0.path) } == true)
        #expect(runner.locate("cupo-no-such-tool-7f3a") == nil)
        #expect(runner.locate("bin/sh") == nil)
        #expect(runner.locate("") == nil)
    }

    @Test func runCapturesStdoutAndExitCode() async throws {
        let output = try await runner.run(executable: echo, arguments: ["hello", "world"], stdin: nil, timeout: 10)
        #expect(output.exitCode == 0)
        #expect(output.stdoutString == "hello world\n")
        #expect(output.stderr.isEmpty)
    }

    /// `posix_spawn` receives an argv array: shell metacharacters in an argument are printed literally and no command is
    /// interpreted. The helper never starts a shell to run the tool’s arguments.
    @Test func argumentsArePassedAsAnArrayWithoutAShell() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let marker = scratch.appendingPathComponent("must-not-be-created")
        let argument = "literal; $(touch \(marker.path)) && echo injected"
        let output = try await runner.run(executable: echo, arguments: [argument], stdin: nil, timeout: 10)
        #expect(output.exitCode == 0)
        #expect(output.stdoutString == argument + "\n")
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    @Test func nonZeroExitIsReturnedNotThrown() async throws {
        let output = try await runner.run(executable: shell, arguments: ["-c", "echo failed >&2; exit 3"], stdin: nil, timeout: 10)
        #expect(output.exitCode == 3)
        #expect(output.stdout.isEmpty)
        #expect(output.stderr == Data("failed\n".utf8))
    }

    @Test func stdinIsDeliveredThenClosed() async throws {
        let output = try await runner.run(executable: cat, arguments: [], stdin: Data("alpha\nbeta\n".utf8), timeout: 10)
        #expect(output.exitCode == 0)
        #expect(output.stdoutString == "alpha\nbeta\n")
    }

    @Test func stdinLargerThanThePipeBufferIsDeliveredInFull() async throws {
        let input = Data((0..<(1024 * 1024)).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let output = try await runner.run(executable: cat, arguments: [], stdin: input, timeout: 30)
        #expect(output.exitCode == 0)
        #expect(output.stdout == input)
    }

    @Test func absentStdinReadsEndOfFileImmediately() async throws {
        let output = try await runner.run(executable: cat, arguments: [], stdin: nil, timeout: 10)
        #expect(output.exitCode == 0)
        #expect(output.stdout.isEmpty)
    }

    @Test func stdinWrittenToAChildThatExitedDoesNotKillTheProcess() async throws {
        let output = try await runner.run(
            executable: shell,
            arguments: ["-c", "exit 0"],
            stdin: Data(repeating: 0x41, count: 1_000_000),
            timeout: 10
        )
        #expect(output.exitCode == 0)
    }

    @Test func largeOutputOnBothStreamsDoesNotDeadlock() async throws {
        let output = try await runner.run(
            executable: shell,
            arguments: ["-c", #"i=0; while [ $i -lt 200 ]; do printf '%01024d' 0; printf '%01024d' 0 >&2; i=$((i+1)); done"#],
            stdin: nil,
            timeout: 20
        )
        #expect(output.exitCode == 0)
        #expect(output.stdout.count == 204_800)
        #expect(output.stderr.count == 204_800)
    }

    @Test func outputBeyondEightMegabytesIsDiscardedWithoutBlockingTheChild() async throws {
        let output = try await runner.run(
            executable: shell,
            arguments: ["-c", #"i=0; while [ $i -lt 9216 ]; do printf '%01024d' 0; i=$((i+1)); done; echo finished"#],
            stdin: nil,
            timeout: 60
        )
        #expect(output.exitCode == 0)
        #expect(output.stdout.count == 8 * 1024 * 1024)
    }

    @Test func stderrBeyondEightMegabytesIsDiscardedWithoutBlockingTheChild() async throws {
        let output = try await runner.run(
            executable: shell,
            arguments: ["-c", #"i=0; while [ $i -lt 9216 ]; do printf '%01024d' 0 >&2; i=$((i+1)); done; echo finished"#],
            stdin: nil,
            timeout: 60
        )
        #expect(output.exitCode == 0)
        #expect(output.stderr.count == 8 * 1024 * 1024)
        #expect(output.stdoutString == "finished\n")
    }

    @Test func timeoutTerminatesTheChildAndThrows() async throws {
        // The outcome is checked, not how long it took: the child must be gone once `run` has returned.
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let pidFile = scratch.appendingPathComponent("pid")
        do {
            _ = try await runner.run(
                executable: shell,
                arguments: ["-c", "echo $$ > '\(pidFile.path)'; exec sleep 30"],
                stdin: nil,
                timeout: startupAllowance
            )
            Issue.record("run returned instead of timing out")
        } catch let error as ProviderError {
            #expect(error == .network("sh did not finish in time."))
        }
        let pid = try await waitForPID(in: pidFile)
        #expect(processIsGone(pid))
    }

    @Test func childThatIgnoresSIGTERMIsKilledAndReaped() async throws {
        // The child ignores SIGTERM, so only the SIGKILL after the grace period can end it: its being gone shows that the
        // escalation happened. The length of the grace period is a timing property, and no test asserts elapsed time.
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let pidFile = scratch.appendingPathComponent("pid")
        do {
            _ = try await runner.run(
                executable: shell,
                arguments: ["-c", "trap '' TERM; echo $$ > '\(pidFile.path)'; while :; do :; done"],
                stdin: nil,
                timeout: startupAllowance
            )
            Issue.record("run returned instead of timing out")
        } catch let error as ProviderError {
            #expect(error == .network("sh did not finish in time."))
        }
        let pid = try await waitForPID(in: pidFile)
        #expect(processIsGone(pid))
    }

    @Test func cancellingTheCallerTerminatesTheChildAndThrowsCancellation() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let pidFile = scratch.appendingPathComponent("pid")
        let runner = self.runner
        let shell = self.shell
        let task = Task {
            try await runner.run(
                executable: shell,
                arguments: ["-c", "echo $$ > '\(pidFile.path)'; exec sleep 30"],
                stdin: nil,
                timeout: 60
            )
        }
        let pid = try await waitForPID(in: pidFile)
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("a cancelled run returned normally")
        } catch is CancellationError {
            // Expected: the caller learns it was cancelled, not that the tool failed.
        }
        #expect(processIsGone(pid))
    }

    @Test func missingExecutableThrowsNotInstalled() async {
        await expectNotInstalled(URL(fileURLWithPath: "/nonexistent/cupo-tool"), name: "cupo-tool")
    }

    @Test func nonExecutableFileThrowsNotInstalled() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("plain.txt")
        try Data("text".utf8).write(to: file)
        await expectNotInstalled(file, name: "plain.txt")
    }

    @Test func converseReturnsLinesUpToAndIncludingTheCompletingOne() async throws {
        let lines = try await runner.converse(
            executable: cat,
            arguments: [],
            stdinLines: ["alpha", "beta", "gamma"],
            timeout: 10,
            isComplete: { $0 == "beta" }
        )
        #expect(lines == ["alpha", "beta"])
    }

    @Test func converseKeepsStdinOpenUntilTheCallerIsDone() async throws {
        // The child prints "ready" and then waits for end-of-file. Only closing stdin lets it finish, and then it would print
        // "done" as well. The converse therefore returns just "ready", which shows that stdin stayed open until the timeout.
        let lines = try await runner.converse(
            executable: shell,
            arguments: ["-c", "echo ready; cat > /dev/null; echo done"],
            stdinLines: ["x"],
            timeout: startupAllowance,
            isComplete: { $0 == "done" }
        )
        #expect(lines == ["ready"])
    }

    @Test func converseReturnsWhenTheChildCloses() async throws {
        let lines = try await runner.converse(
            executable: shell,
            arguments: ["-c", "echo first; printf last"],
            stdinLines: [],
            timeout: 10,
            isComplete: { _ in false }
        )
        #expect(lines == ["first", "last"])
    }

    @Test func converseSplitsChunksAndDropsCarriageReturns() async throws {
        let lines = try await runner.converse(
            executable: shell,
            arguments: ["-c", #"printf 'par'; sleep 0.2; printf 'tial\r\nnext\r\n'; exec sleep 30"#],
            stdinLines: [],
            timeout: 10,
            isComplete: { $0 == "next" }
        )
        #expect(lines == ["partial", "next"])
    }

    @Test func converseTimeoutReturnsWhatWasReadAndTerminatesTheChild() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let pidFile = scratch.appendingPathComponent("pid")
        let lines = try await runner.converse(
            executable: shell,
            arguments: ["-c", "echo $$ > '\(pidFile.path)'; exec cat"],
            stdinLines: ["one"],
            timeout: startupAllowance,
            isComplete: { _ in false }
        )
        #expect(lines == ["one"])
        let pid = try await waitForPID(in: pidFile)
        #expect(processIsGone(pid))
    }

    @Test func converseWithAMissingExecutableThrowsNotInstalled() async {
        do {
            _ = try await runner.converse(
                executable: URL(fileURLWithPath: "/nonexistent/cupo-tool"),
                arguments: [],
                stdinLines: [],
                timeout: 5,
                isComplete: { _ in true }
            )
            Issue.record("converse started a tool that does not exist")
        } catch let error as ProviderError {
            #expect(error == .notInstalled("cupo-tool is not installed or could not be started."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func converseTerminatesTheChildWhenItCompletes() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let pidFile = scratch.appendingPathComponent("pid")
        let lines = try await runner.converse(
            executable: shell,
            arguments: ["-c", "echo $$ > '\(pidFile.path)'; exec cat"],
            stdinLines: ["done"],
            timeout: 10,
            isComplete: { $0 == "done" }
        )
        #expect(lines == ["done"])
        let pid = try await waitForPID(in: pidFile)
        #expect(processIsGone(pid))
    }

    @Test func converseStopsCollectingAtEightMegabytesAndTerminatesTheChild() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let pidFile = scratch.appendingPathComponent("pid")
        let script = "echo $$ > '\(pidFile.path)'; line=$(printf '%01024d' 0); while :; do echo \"$line\"; done"
        let lines = try await runner.converse(
            executable: shell,
            arguments: ["-c", script],
            stdinLines: [],
            timeout: 60,
            isComplete: { _ in false }
        )
        // Each line is 1 024 characters and a newline. Collection ends at the 8 MB cap, so no line beyond it is kept.
        let consumed = lines.reduce(0) { $0 + $1.utf8.count + 1 }
        #expect(consumed <= 8 * 1024 * 1024)
        #expect(consumed > 8 * 1024 * 1024 - 1025)
        let pid = try await waitForPID(in: pidFile)
        #expect(processIsGone(pid))
    }

    @Test func cancellingAConversationTerminatesTheChild() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let pidFile = scratch.appendingPathComponent("pid")
        let runner = self.runner
        let shell = self.shell
        let task = Task {
            try await runner.converse(
                executable: shell,
                arguments: ["-c", "echo $$ > '\(pidFile.path)'; exec cat"],
                stdinLines: [],
                timeout: 60,
                isComplete: { _ in false }
            )
        }
        let pid = try await waitForPID(in: pidFile)
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("a cancelled conversation returned normally")
        } catch is CancellationError {
            // Expected: the caller learns it was cancelled.
        }
        #expect(processIsGone(pid))
    }

    @Test func childrenInheritTheEnvironmentWithTheToolPathNoColorAndADumbTerminal() async throws {
        let output = try await runner.run(
            executable: shell,
            arguments: ["-c", #"echo "PATH=$PATH"; echo "NO_COLOR=$NO_COLOR"; echo "TERM=$TERM""#],
            stdin: nil,
            timeout: 10
        )
        let lines = output.stdoutString.split(separator: "\n").map(String.init)
        #expect(lines.contains("NO_COLOR=1"))
        #expect(lines.contains("TERM=dumb"))
        let path = lines.first { $0.hasPrefix("PATH=") } ?? ""
        #expect(path.hasPrefix("PATH=/opt/homebrew/bin:/usr/local/bin:"))
        let existing = ProcessInfo.processInfo.environment["PATH"] ?? ""
        #expect(!existing.isEmpty && path.hasSuffix(existing))
    }

    @Test func repeatedCallsLeaveNoDescriptorsBehind() async throws {
        _ = try await runner.run(executable: echo, arguments: ["warm up"], stdin: nil, timeout: 10)
        let before = openDescriptorCount()
        for _ in 0..<10 {
            _ = try await runner.run(executable: echo, arguments: ["x"], stdin: Data("y\n".utf8), timeout: 10)
            _ = try await runner.run(executable: cat, arguments: [], stdin: nil, timeout: 10)
            _ = try await runner.converse(executable: cat, arguments: [], stdinLines: ["z"], timeout: 10, isComplete: { $0 == "z" })
        }
        #expect(openDescriptorCount() == before)
    }
}
