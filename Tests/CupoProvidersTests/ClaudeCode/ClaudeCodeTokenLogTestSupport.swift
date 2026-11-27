import Foundation
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Shared setup for the Claude Code token-log tests: the projects folder, log lines built by hand, and a file system that
/// counts reads of file contents. The lines are invented; none of them comes from a real session.
enum ClaudeCodeTokenLogTestSupport {
    /// The projects folder in the fake home, `/Users/tester/.claude/projects`.
    static let projects = "/Users/tester/.claude/projects"

    /// The token counts of the default assistant line: 1 200 input, 250 output, 300 cache writes and 4 500 cache reads.
    static let defaultUsage = #"{"input_tokens":1200,"cache_creation_input_tokens":300,"cache_read_input_tokens":4500,"output_tokens":250}"#

    /// Stores a log at `relativePath` under the projects folder, last modified at `modified`.
    static func writeLog(_ files: InMemoryFileAccess, _ relativePath: String, modified: Date) {
        files.setFile(URL(fileURLWithPath: projects + "/" + relativePath), "", modified: modified)
    }

    /// One line of a session log, built by hand the way Claude Code writes it: compact JSON with the message identifier,
    /// the usage, a text reply and the timestamp. Each argument can be left out to test a missing field.
    static func line(
        type: String = "assistant",
        messageID: String? = "msg_TEST0000000000000001",
        timestamp: String? = "2026-10-11T15:50:00Z",
        usage: String = defaultUsage
    ) -> String {
        var message = [#""role":"assistant""#, #""content":[{"type":"text","text":"Example reply text."}]"#, #""usage":\#(usage)"#]
        if let messageID {
            message.insert(#""id":"\#(messageID)""#, at: 0)
        }
        var members = [#""parentUuid":"TEST-PARENT-0001""#, #""sessionId":"TEST-SESSION-0001""#, #""type":"\#(type)""#]
        members.append(#""message":{\#(message.joined(separator: ","))}"#)
        if let timestamp {
            members.append(#""timestamp":"\#(timestamp)""#)
        }
        return "{\(members.joined(separator: ","))}"
    }
}

/// A `FileAccess` that forwards to an in-memory file system and counts every read of file contents.
///
/// A token-log reader lists folders and reads modification dates only, so its tests check that the count stays at zero.
/// The default `read(from:offset:maxLength:)` and `fileSize(of:)` go through `contents(of:)`, so they are counted too.
final class FileContentReadCounter: FileAccess, @unchecked Sendable {
    private let base: InMemoryFileAccess
    private let lock = NSLock()
    private var reads = 0

    init(_ base: InMemoryFileAccess) {
        self.base = base
    }

    /// How many times the contents of a file were read.
    var contentReads: Int {
        lock.withLock { reads }
    }

    func contents(of url: URL) throws -> Data {
        lock.withLock { reads += 1 }
        return try base.contents(of: url)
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
}
