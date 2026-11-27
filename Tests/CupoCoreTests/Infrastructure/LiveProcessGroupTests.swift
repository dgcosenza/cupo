import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// A tool’s helper processes end with the tool when a call times out, is cancelled or completes (F6), and a helper that
/// leaves the process group cannot keep a conversation open (F14). Only `/bin/sh` and standard system tools are used,
/// confined for the fake home folder of the tests.
@Suite(.serialized) struct LiveProcessGroupTests {
    private let runner = LiveProcessRunner(home: TestEnvironment.home)
    private let shell = URL(fileURLWithPath: "/bin/sh")
    /// The timeout of a call whose helper must start before the timeout fires. It only bounds the test: a sandboxed shell on a
    /// loaded machine can take seconds to start, and no assertion depends on elapsed time.
    private let startupAllowance: TimeInterval = 10

    private struct HelperNeverReportedItsPID: Error {}

    /// A fresh directory under the system temporary folder. Never the home directory.
    private func makeScratchDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-f6-group-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Polls until the process has written its process ID to `file`.
    private func waitForPID(in file: URL) async throws -> Int32 {
        for _ in 0..<250 {
            if let text = try? String(contentsOf: file, encoding: .utf8),
               let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return pid
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw HelperNeverReportedItsPID()
    }

    /// `true` once the process is gone. A zombie still answers `kill(pid, 0)`, so this also shows the process was reaped.
    private func processIsGone(_ pid: Int32) -> Bool {
        let result = kill(pid, 0)
        return result == -1 && errno == ESRCH
    }

    /// Waits for the process to be gone, checking every 20 ms for about `seconds`, and reports whether it is. The bound counts the
    /// checks rather than reading the clock, so a loaded machine only makes each check later.
    private func waitUntilGone(_ pid: Int32, seconds: Double) async -> Bool {
        for _ in 0..<Int(seconds * 50) {
            if processIsGone(pid) {
                return true
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return processIsGone(pid)
    }

    /// The provider error `operation` throws, or `nil` when it returns normally or throws something else.
    private func thrownProviderError<T>(_ operation: () async throws -> T) async -> ProviderError? {
        do {
            _ = try await operation()
            return nil
        } catch let error as ProviderError {
            return error
        } catch {
            return nil
        }
    }

    @Test func aHelperStartedByATimedOutToolIsStopped() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let helperFile = scratch.appendingPathComponent("helper")

        let error = await thrownProviderError {
            try await runner.run(
                executable: shell,
                arguments: ["-c", "sleep 30 & echo $! > '\(helperFile.path)'; wait"],
                stdin: nil,
                timeout: startupAllowance
            )
        }

        #expect(error == .network("sh did not finish in time."))
        let helper = try await waitForPID(in: helperFile)
        #expect(await waitUntilGone(helper, seconds: 5))
    }

    @Test func aHelperStartedByACancelledToolIsStopped() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let helperFile = scratch.appendingPathComponent("helper")
        let runner = self.runner
        let shell = self.shell
        let task = Task {
            try await runner.run(
                executable: shell,
                arguments: ["-c", "sleep 30 & echo $! > '\(helperFile.path)'; wait"],
                stdin: nil,
                timeout: 60
            )
        }
        let helper = try await waitForPID(in: helperFile)

        task.cancel()
        _ = try? await task.value

        #expect(await waitUntilGone(helper, seconds: 5))
    }

    @Test func aHelperStartedByAConversationIsStoppedWhenTheConversationCompletes() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let helperFile = scratch.appendingPathComponent("helper")

        let lines = try await runner.converse(
            executable: shell,
            arguments: ["-c", "sleep 30 & echo $! > '\(helperFile.path)'; echo done; cat"],
            stdinLines: [],
            timeout: 10,
            isComplete: { $0 == "done" }
        )

        #expect(lines == ["done"])
        let helper = try await waitForPID(in: helperFile)
        #expect(await waitUntilGone(helper, seconds: 5))
    }

    @Test func aToolRunsAsTheLeaderOfItsOwnProcessGroup() async throws {
        // `ps` cannot be started under the sandbox launcher (its set-user-ID bit is refused), so perl reports the group.
        let output = try await runner.run(
            executable: shell,
            arguments: ["-c", "echo $$ $(/usr/bin/perl -e 'print getpgrp(0)')"],
            stdin: nil,
            timeout: 10
        )

        let words = output.stdoutString.split(whereSeparator: \.isWhitespace).map(String.init)
        #expect(words.count == 2)
        #expect(words.first == words.last)
    }

    @Test func aHelperThatLeavesTheGroupCannotHoldAConversationOpen() async throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let escapedFile = scratch.appendingPathComponent("escaped")
        // The helper calls setsid, so no signal to the group reaches it, and it keeps the output pipe open for a minute.
        let script = "perl -MPOSIX -e 'POSIX::setsid(); exec \"sleep\", 60' & echo $! > '\(escapedFile.path)'; echo ready; cat"

        let lines = try await runner.converse(
            executable: shell,
            arguments: ["-c", script],
            stdinLines: [],
            timeout: startupAllowance,
            isComplete: { $0 == "never" }
        )

        // Ordering, not elapsed time: a conversation that waited for the escaped helper’s pipe would return only after the
        // helper had exited, so the helper must still be running at the moment the conversation returns.
        let escaped = try? await waitForPID(in: escapedFile)
        let stillRunning = escaped.map { kill($0, 0) == 0 } ?? false
        // Cupo cannot reach the escaped helper, so the test stops it by its process ID.
        if let escaped {
            kill(escaped, SIGKILL)
        }
        #expect(lines == ["ready"])
        #expect(stillRunning)
    }
}
