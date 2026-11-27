import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Wraps the fake process runner and records each `run` call with its stdin and timeout, which `FakeProcessRunner` does not keep.
final class OpenCodeRunRecorder: ProcessRunner, @unchecked Sendable {
    /// One `run` call as the provider made it.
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

    /// Records one call. Synchronous, so the lock is never held across a suspension point.
    private func append(_ call: Call) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(call)
    }
}

/// Fakes for one OpenCode test. The home folder is `/Users/tester`, the clock starts at `now` (Sunday 2026-10-11, 15:53:20 UTC),
/// and the provider's calendar is UTC with Monday as the first weekday, so every boundary is easy to name.
struct OpenCodeRig {
    let parts: TestParts
    let runs: OpenCodeRunRecorder
    let calendar: Calendar

    /// OpenCode's database in its default place, `/Users/tester/.local/share/opencode/opencode.db`.
    static let database = URL(fileURLWithPath: "/Users/tester/.local/share/opencode/opencode.db")
    /// The default keys file, `/Users/tester/.config/opencode/keys.env`.
    static let keysFile = URL(fileURLWithPath: "/Users/tester/.config/opencode/keys.env")
    /// OpenCode's own sign-in file, `/Users/tester/.local/share/opencode/auth.json`.
    static let authFile = URL(fileURLWithPath: "/Users/tester/.local/share/opencode/auth.json")
    /// OpenCode's log in its default place, `/Users/tester/.local/share/opencode/log/opencode.log`.
    static let log = URL(fileURLWithPath: "/Users/tester/.local/share/opencode/log/opencode.log")
    /// The `sqlite3` tool that the provider runs.
    static let sqliteTool = "sqlite3"

    /// A rig at `now`, with a UTC calendar whose first weekday is Monday.
    init(now: Date = TestEnvironment.referenceNow) {
        let parts = TestEnvironment.make(now: now)
        self.parts = parts
        runs = OpenCodeRunRecorder(wrapping: parts.processes)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2
        self.calendar = calendar
    }

    /// The environment of the rig: the fakes, with every `run` call recorded.
    var environment: ProviderEnvironment {
        var environment = parts.environment
        environment.processes = runs
        return environment
    }

    /// The provider under test, with the rig's calendar.
    var provider: OpenCodeProvider { OpenCodeProvider(calendar: calendar) }

    /// An OpenCode account with the given settings overrides.
    static func account(settings: [String: String] = [:]) -> AgentAccount {
        AgentAccount(name: "OpenCode", provider: .openCode, settings: settings)
    }

    /// Stores an empty file at OpenCode's default database path, so the database exists.
    func addDatabase(at url: URL = OpenCodeRig.database) {
        parts.files.setFile(url, "")
    }

    /// Makes `sqlite3` answer every call with `stdout` and `exitCode`.
    func answerQueries(_ stdout: String, exitCode: Int32 = 0) {
        parts.processes.onRun(tool: OpenCodeRig.sqliteTool) { _, _ in
            ProcessOutput(exitCode: exitCode, stdout: Data(stdout.utf8))
        }
    }

    /// Makes `sqlite3` answer one call with each answer in order; the last answer repeats for any call beyond them.
    func answerQueries(inOrder answers: [(stdout: String, exitCode: Int32)]) {
        let queue = OpenCodeAnswerQueue(answers)
        parts.processes.onRun(tool: OpenCodeRig.sqliteTool) { _, _ in
            let answer = queue.next()
            return ProcessOutput(exitCode: answer.exitCode, stdout: Data(answer.stdout.utf8))
        }
    }

    /// Answers every OpenRouter key request with `status` and `json`.
    func answerKey(status: Int, json: String) {
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key", status: status, json: json)
    }

    /// Answers every OpenRouter credits request with `status` and `json`.
    func answerCredits(status: Int, json: String) {
        parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/credits", status: status, json: json)
    }

    /// Stores a text file in the fake file system.
    func write(_ contents: String, at url: URL) {
        parts.files.setFile(url, contents)
    }

    /// The reading that `fetchUsage` returns for `account`. Throws whatever `fetchUsage` throws.
    func reading(for account: AgentAccount) async throws -> ProviderReading {
        try await provider.fetchUsage(for: account, in: environment)
    }

    /// The `ProviderError` that `fetchUsage` throws for `account`. A reading, or an error of another type, is recorded as an issue.
    func providerError(for account: AgentAccount) async -> ProviderError? {
        do {
            _ = try await provider.fetchUsage(for: account, in: environment)
            Issue.record("fetchUsage returned a reading where an error was expected.")
        } catch let error as ProviderError {
            return error
        } catch {
            Issue.record("fetchUsage threw \(type(of: error)), which is not a ProviderError.")
        }
        return nil
    }

    /// The error that `fetchUsage` throws for `account`, of any type. `nil` when it returns a reading.
    func thrownError(for account: AgentAccount) async -> (any Error)? {
        do {
            _ = try await provider.fetchUsage(for: account, in: environment)
            return nil
        } catch {
            return error
        }
    }
}

/// A failure that is not a `ProviderError`, to check that any other error from a request or a tool is read as a plain failure.
struct OpenCodeTransportFailure: Error {}

/// A thread-safe queue of scripted answers for `answerQueries(inOrder:)`.
final class OpenCodeAnswerQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [(stdout: String, exitCode: Int32)]

    init(_ answers: [(stdout: String, exitCode: Int32)]) {
        self.answers = answers
    }

    /// The next answer; the last one repeats when the calls outnumber the answers.
    func next() -> (stdout: String, exitCode: Int32) {
        lock.lock()
        defer { lock.unlock() }
        guard answers.count > 1 else { return answers.first ?? ("[]", 0) }
        return answers.removeFirst()
    }
}
