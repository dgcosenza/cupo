import Foundation
import CupoCore
import CupoTestSupport

/// Shared helpers for the Codex tests: accounts, file locations, failure capture and a process runner that records
/// how it was called. Everything here is built on the fakes; no test touches the network, the keychain or the disk.
enum CodexTestSupport {
    /// Values from the fixtures that must never reach an error message, a reading or any request except the bearer header.
    static let secrets = [
        "FAKE-CODEX-ACCESS-TOKEN",
        "FAKE-CODEX-REFRESH-TOKEN",
        "FAKE-ID-TOKEN",
        "FAKE-OPENAI-API-KEY",
        "00000000-1111-2222-3333-444444444444",
    ]

    /// The three stdin lines that `docs/PROVIDERS.md` specifies for the CLI bridge.
    static let expectedStdinLines = [
        #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"clientInfo":{"name":"cupo","title":"Cupo","version":"1.0"}}}"#,
        #"{"jsonrpc":"2.0","method":"initialized"}"#,
        #"{"jsonrpc":"2.0","id":1,"method":"account/rateLimits/read"}"#,
    ]

    static func account(settings: [String: String] = [:]) -> AgentAccount {
        AgentAccount(name: "Codex", provider: .codex, settings: settings)
    }

    /// Stores `auth.json` with `text` in `directory`.
    static func writeAuth(_ files: InMemoryFileAccess, _ text: String, directory: String = "/Users/tester/.codex") {
        files.setFile(URL(fileURLWithPath: directory + "/auth.json"), text)
    }

    /// Answers the usage endpoint with `status`, `json` and `headers`.
    static func usageRoute(_ http: FakeHTTPClient, status: Int, json: String, headers: [String: String] = [:]) {
        http.on("GET", urlContaining: "wham/usage", status: status, json: json, headers: headers)
    }

    /// Runs `operation` and returns the error it threw, or `nil` when it returned a reading.
    static func thrownError(_ operation: () async throws -> ProviderReading) async -> Error? {
        do {
            _ = try await operation()
            return nil
        } catch {
            return error
        }
    }

    /// Every text an error exposes to the user or to a log: its message and its description.
    static func texts(of error: Error) -> [String] {
        var texts = [String(describing: error)]
        if let providerError = error as? ProviderError {
            texts.append(providerError.message)
        }
        return texts
    }
}

/// A `ProcessRunner` that forwards to a `FakeProcessRunner` and records the timeout and completion test of each conversation.
final class CodexRecordingProcessRunner: ProcessRunner, @unchecked Sendable {
    let fake: FakeProcessRunner
    private let lock = NSLock()
    private var timeouts: [TimeInterval] = []
    private var completionTest: (@Sendable (String) -> Bool)?

    init(_ fake: FakeProcessRunner) {
        self.fake = fake
    }

    /// The timeout passed to each `converse` call, in order.
    var recordedTimeouts: [TimeInterval] {
        lock.lock()
        defer { lock.unlock() }
        return timeouts
    }

    /// The completion test passed to the most recent `converse` call.
    var lastCompletionTest: (@Sendable (String) -> Bool)? {
        lock.lock()
        defer { lock.unlock() }
        return completionTest
    }

    func locate(_ tool: String) -> URL? {
        fake.locate(tool)
    }

    /// Keeps the arguments of one `converse` call. Synchronous, so the lock is never held across a suspension point.
    private func record(timeout: TimeInterval, isComplete: @escaping @Sendable (String) -> Bool) {
        lock.lock()
        defer { lock.unlock() }
        timeouts.append(timeout)
        completionTest = isComplete
    }

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        try await fake.run(executable: executable, arguments: arguments, stdin: stdin, timeout: timeout)
    }

    func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        record(timeout: timeout, isComplete: isComplete)
        return try await fake.converse(
            executable: executable,
            arguments: arguments,
            stdinLines: stdinLines,
            timeout: timeout,
            isComplete: isComplete
        )
    }
}
