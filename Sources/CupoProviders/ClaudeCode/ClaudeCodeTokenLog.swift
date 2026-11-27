import Foundation
import CupoCore

/// Counts the tokens of Claude Code requests from the session logs under `~/.claude/projects`.
///
/// Only the token numbers, the timestamp and the message identifier of an assistant line leave the reader. The
/// conversation text in a log is never kept, returned or logged.
public struct ClaudeCodeTokenLog: TokenLogReader {
    public let kind: ProviderKind = .claudeCode

    /// Creates the reader. It holds no state, so one instance serves every account.
    public init() {}

    /// The `*.jsonl` logs under `~/.claude/projects` that were modified at or after `since`. Session logs sit directly in
    /// a project folder and sub-agent logs deeper down, so the folders are searched six levels deep.
    public func logFiles(for account: AgentAccount, modifiedSince since: Date, in environment: ProviderEnvironment) -> [URL] {
        var found: [URL] = []
        Self.collectLogs(in: environment.home(".claude", "projects"), depth: 0, since: since,
                         files: environment.files, into: &found)
        return found.sorted { $0.path < $1.path }
    }

    /// The sample an assistant message carries, or `nil` for every other line. See `ClaudeCodeTokenLine`.
    public func sample(fromLine line: String) -> TokenSample? {
        ClaudeCodeTokenLine.sample(fromLine: line)
    }

    /// The deepest folder level searched below `projects`. A sub-agent log sits five levels down.
    private static let maximumDepth = 6

    /// Adds the logs directly in `folder`, then searches its sub-folders while `depth` is below the limit.
    private static func collectLogs(
        in folder: URL,
        depth: Int,
        since: Date,
        files: any FileAccess,
        into found: inout [URL]
    ) {
        // A missing or unreadable folder simply holds no logs. Only a folder can be listed, so a file ends the descent.
        guard let children = try? files.contentsOfDirectory(at: folder) else { return }
        for child in children {
            if child.pathExtension == "jsonl" {
                if let modified = files.modificationDate(of: child), modified >= since {
                    found.append(child)
                }
            } else if depth < maximumDepth {
                collectLogs(in: child, depth: depth + 1, since: since, files: files, into: &found)
            }
        }
    }
}
