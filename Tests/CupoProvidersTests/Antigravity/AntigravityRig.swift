import Foundation
import CupoCore
import CupoTestSupport

/// Wraps the fake process runner and records every `run` call with its executable, arguments, stdin and timeout.
///
/// `FakeProcessRunner` keeps the arguments but not the stdin data or the timeout, and the specification fixes both.
final class AntigravityRunRecorder: ProcessRunner, @unchecked Sendable {
    struct Call: Equatable {
        var executable: URL
        var arguments: [String]
        var stdin: Data?
        var timeout: TimeInterval
    }

    private let lock = NSLock()
    private let inner: FakeProcessRunner
    private var recorded: [Call] = []

    init(wrapping inner: FakeProcessRunner) {
        self.inner = inner
    }

    /// Every `run` call so far, in order.
    var runs: [Call] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func locate(_ tool: String) -> URL? {
        inner.locate(tool)
    }

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        append(Call(executable: executable, arguments: arguments, stdin: stdin, timeout: timeout))
        return try await inner.run(executable: executable, arguments: arguments, stdin: stdin, timeout: timeout)
    }

    func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        try await inner.converse(executable: executable, arguments: arguments, stdinLines: stdinLines, timeout: timeout, isComplete: isComplete)
    }

    /// Records one call. Kept synchronous so the lock is never held across a suspension point.
    private func append(_ call: Call) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(call)
    }
}

/// Wraps a file access and records every call, so a test can show that a provider read no file at all.
final class AntigravityAccessRecorder: FileAccess, @unchecked Sendable {
    private let lock = NSLock()
    private let inner: any FileAccess
    private var calls: [String] = []

    init(wrapping inner: any FileAccess) {
        self.inner = inner
    }

    /// Every call made so far, described as the operation and the path.
    var recordedCalls: [String] {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    func contents(of url: URL) throws -> Data {
        note("contents \(url.path)")
        return try inner.contents(of: url)
    }

    func fileExists(at url: URL) -> Bool {
        note("exists \(url.path)")
        return inner.fileExists(at: url)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        note("list \(url.path)")
        return try inner.contentsOfDirectory(at: url)
    }

    func modificationDate(of url: URL) -> Date? {
        note("modified \(url.path)")
        return inner.modificationDate(of: url)
    }

    func resolvingSymlinks(in url: URL) -> URL {
        note("resolve \(url.path)")
        return inner.resolvingSymlinks(in: url)
    }

    /// Records one call. Kept synchronous so the lock is never held across a suspension point.
    private func note(_ call: String) {
        lock.lock()
        defer { lock.unlock() }
        calls.append(call)
    }
}

/// Fakes for one provider test. `agy` sits at `/opt/homebrew/bin/agy` unless `located` is false, and its `/usage` answer is `answer`.
struct AntigravityRig {
    let parts: TestParts
    let runs: AntigravityRunRecorder
    let files: AntigravityAccessRecorder
    let environment: ProviderEnvironment

    /// The `agy` location that the located-tool tests expect.
    static let agyURL = URL(fileURLWithPath: "/opt/homebrew/bin/agy")

    init(
        now: Date = AntigravityFixtures.fixtureNow,
        located: Bool = true,
        answer: @escaping @Sendable ([String], Data?) throws -> ProcessOutput
    ) {
        parts = TestEnvironment.make(now: now)
        if located {
            parts.processes.setTool("agy", at: Self.agyURL)
        }
        parts.processes.onRun(tool: "agy", answer)
        runs = AntigravityRunRecorder(wrapping: parts.processes)
        files = AntigravityAccessRecorder(wrapping: parts.files)
        var environment = parts.environment
        environment.processes = runs
        environment.files = files
        self.environment = environment
    }
}
