import Foundation
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Fakes and log writers for the token probe tests. Every log is invented and small, and each one lives in memory.
enum ProbeTokenTestSupport {
    /// 2026-10-11T15:53:20Z, the reference instant of the fakes.
    static let now = TestEnvironment.referenceNow

    /// Stores a Claude Code session log under the fake projects folder, with one line per entry of `lines`, modified at `modified`.
    static func writeClaudeLog(_ files: InMemoryFileAccess, _ relativePath: String, lines: [String], modified: Date) {
        let text = lines.joined(separator: "\n") + "\n"
        files.setFile(URL(fileURLWithPath: ClaudeCodeTokenLogTestSupport.projects + "/" + relativePath), text, modified: modified)
    }

    /// One assistant line of a Claude Code log, with the given message identifier, time and token counts.
    static func claudeLine(messageID: String, timestamp: String, input: Int, output: Int, cacheWrite: Int, cacheRead: Int) -> String {
        let usage = #"{"input_tokens":\#(input),"output_tokens":\#(output),"cache_creation_input_tokens":\#(cacheWrite),"cache_read_input_tokens":\#(cacheRead)}"#
        return ClaudeCodeTokenLogTestSupport.line(messageID: messageID, timestamp: timestamp, usage: usage)
    }

    /// Stores a Codex rollout log under the fake Codex home, with `lines`, modified at `modified`.
    static func writeCodexLog(_ files: InMemoryFileAccess, lines: [String], modified: Date) {
        let path = CodexTokenLogTestSupport.home + "/sessions/2026/10/11/rollout-2026-10-11T14-53-20-TEST.jsonl"
        files.setFile(URL(fileURLWithPath: path), lines.joined(separator: "\n") + "\n", modified: modified)
    }

    /// A single small Claude Code log, for tests that do not count its lines.
    static func writeOneClaudeLog(_ files: InMemoryFileAccess) {
        writeClaudeLog(files, "app/session.jsonl", lines: [
            claudeLine(messageID: "msg_TEST-ONE", timestamp: "2026-10-11T14:53:20Z", input: 1, output: 1, cacheWrite: 0, cacheRead: 0),
        ], modified: now)
    }
}

/// A token counter that answers from a script, one entry per call, and records what each call received. A call past the end
/// of the script answers `nil`, which is a backlog that never clears. Each call can advance a fake clock, so a test can time a count.
actor ScriptedTokenCounter: TokenCounter {
    private var script: [[TokenTally]?]
    private let clock: TestClock?
    private let secondsPerCall: TimeInterval
    /// How many times the counter was called.
    private(set) var callCount = 0
    /// The accounts the calls received, in order.
    private(set) var accounts: [AgentAccount] = []
    /// The intervals the calls received, in order.
    private(set) var intervalsReceived: [[DateInterval]] = []

    /// A counter that answers `script` in order. `clock` advances by `secondsPerCall` at every call.
    init(_ script: [[TokenTally]?], clock: TestClock? = nil, secondsPerCall: TimeInterval = 0) {
        self.script = script
        self.clock = clock
        self.secondsPerCall = secondsPerCall
    }

    func tallies(for account: AgentAccount, reader: any TokenLogReader, intervals: [DateInterval]) async -> [TokenTally]? {
        callCount += 1
        accounts.append(account)
        intervalsReceived.append(intervals)
        clock?.advance(by: secondsPerCall)
        guard !script.isEmpty else { return nil }
        return script.removeFirst()
    }
}

/// Collects the progress lines of a count. It is thread-safe, so the probe can call it from its own task.
final class ProbeLineSink: @unchecked Sendable {
    private let lock = NSLock()
    private var collected: [String] = []

    /// Every line received so far, in order.
    var lines: [String] {
        lock.withLock { collected }
    }

    /// Records one line.
    func append(_ line: String) {
        lock.withLock { collected.append(line) }
    }
}

/// A file system whose files cannot be opened: their contents cannot be read, although they are listed and dated. Their sizes are
/// reported only with `reportsSizes`, as the live file system reports the size of a file that it cannot open.
struct UnreadableFileAccess: FileAccess {
    private let base: InMemoryFileAccess
    private let reportsSizes: Bool

    init(_ base: InMemoryFileAccess, reportsSizes: Bool = false) {
        self.base = base
        self.reportsSizes = reportsSizes
    }

    func contents(of url: URL) throws -> Data {
        throw CocoaError(.fileReadNoPermission)
    }

    func fileExists(at url: URL) -> Bool {
        base.fileExists(at: url)
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        try base.contentsOfDirectory(at: url)
    }

    func modificationDate(of url: URL) -> Date? {
        base.modificationDate(of: url)
    }

    func resolvingSymlinks(in url: URL) -> URL {
        base.resolvingSymlinks(in: url)
    }

    func fileSize(of url: URL) -> UInt64? {
        reportsSizes ? base.fileSize(of: url) : nil
    }

    func read(from url: URL, offset: UInt64, maxLength: Int) throws -> Data {
        throw CocoaError(.fileReadNoPermission)
    }
}

/// A reader that lists the same log twice, as two folders that lead to one file would.
struct DuplicatingLogReader: TokenLogReader {
    /// The log that is listed twice.
    let log: URL

    var kind: ProviderKind { .claudeCode }

    func logFiles(for account: AgentAccount, modifiedSince since: Date, in environment: ProviderEnvironment) -> [URL] {
        [log, log]
    }

    func sample(fromLine line: String) -> TokenSample? {
        nil
    }
}
