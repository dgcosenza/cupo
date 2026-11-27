import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Wraps the fake process runner and records each `run` call with the stdin and timeout, which `FakeProcessRunner` does not keep.
final class GrokBuildRunRecorder: ProcessRunner, @unchecked Sendable {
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

/// Wraps the in-memory file system and records every access, so a test can show which files a fetch touched.
final class GrokBuildFileRecorder: FileAccess, @unchecked Sendable {
    private let lock = NSLock()
    private let inner: any FileAccess
    private var touched: [String] = []

    init(wrapping inner: any FileAccess) {
        self.inner = inner
    }

    /// Every access so far, in order, each as the operation name followed by the path.
    var calls: [String] {
        lock.lock()
        defer { lock.unlock() }
        return touched
    }

    func contents(of url: URL) throws -> Data {
        note("contents", url)
        return try inner.contents(of: url)
    }

    func fileExists(at url: URL) -> Bool {
        note("exists", url)
        return inner.fileExists(at: url)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        note("list", url)
        return try inner.contentsOfDirectory(at: url)
    }

    func modificationDate(of url: URL) -> Date? {
        note("modified", url)
        return inner.modificationDate(of: url)
    }

    func resolvingSymlinks(in url: URL) -> URL {
        note("resolve", url)
        return inner.resolvingSymlinks(in: url)
    }

    /// Records one access. Synchronous, so the lock is never held across a suspension point.
    private func note(_ operation: String, _ url: URL) {
        lock.lock()
        defer { lock.unlock() }
        touched.append("\(operation) \(url.path)")
    }
}

/// Fakes for one Grok Build test. The Grok home is `/Users/tester/.grok`, and the clock starts at `now`.
struct GrokBuildRig {
    let parts: TestParts
    let runs: GrokBuildRunRecorder
    let reads: GrokBuildFileRecorder
    let environment: ProviderEnvironment

    /// The default Grok home, `/Users/tester/.grok`.
    static let home = TestEnvironment.home.appendingPathComponent(".grok")

    init(now: Date = TestEnvironment.referenceNow) {
        let parts = TestEnvironment.make(now: now)
        let runs = GrokBuildRunRecorder(wrapping: parts.processes)
        let reads = GrokBuildFileRecorder(wrapping: parts.files)
        var environment = parts.environment
        environment.processes = runs
        environment.files = reads
        self.parts = parts
        self.runs = runs
        self.reads = reads
        self.environment = environment
    }

    /// A Grok Build account with the given settings overrides.
    static func account(settings: [String: String] = [:]) -> AgentAccount {
        AgentAccount(name: "Grok Build", provider: .grokBuild, settings: settings)
    }

    /// Stores a file in `directory`, which defaults to the Grok home.
    func write(_ name: String, _ contents: String, in directory: URL = GrokBuildRig.home) {
        parts.files.setFile(directory.appendingPathComponent(name), contents)
    }

    /// Answers every billing request with `status`, `json` and `headers`.
    func serveBilling(status: Int = 200, json: String, headers: [String: String] = [:]) {
        parts.http.on("GET", urlContaining: "cli-chat-proxy.grok.com/v1/billing", status: status, json: json, headers: headers)
    }

    /// The reading that `fetchUsage` returns for `account`. Throws whatever `fetchUsage` throws.
    func reading(for account: AgentAccount) async throws -> ProviderReading {
        try await GrokBuildProvider().fetchUsage(for: account, in: environment)
    }

    /// The `ProviderError` that `fetchUsage` throws for `account`. A reading, or an error of another type, is recorded as a test issue and gives `nil`.
    func providerError(for account: AgentAccount) async -> ProviderError? {
        do {
            _ = try await GrokBuildProvider().fetchUsage(for: account, in: environment)
            Issue.record("fetchUsage returned a reading where an error was expected.")
        } catch let error as ProviderError {
            return error
        } catch {
            Issue.record("fetchUsage threw \(type(of: error)), which is not a ProviderError.")
        }
        return nil
    }

    /// `true` when both dates are nil, or both are set and differ by less than a millisecond.
    static func sameInstant(_ lhs: Date?, _ rhs: Date?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (left?, right?):
            return abs(left.timeIntervalSince(right)) < 0.001
        default:
            return false
        }
    }
}
