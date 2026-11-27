import Foundation
import CupoCore

/// Counts the tokens of Codex requests from the rollout logs in the Codex home.
///
/// Only the token numbers, the timestamp and the running total of a `token_count` event leave the reader. The
/// conversation text in a log is never kept, returned or logged.
public struct CodexTokenLog: TokenLogReader {
    public let kind: ProviderKind = .codex

    /// Creates the reader. It holds no state, so one instance serves every account.
    public init() {}

    /// The `rollout-*.jsonl` logs under the `sessions` and `archived_sessions` folders of the account’s Codex home that
    /// were modified at or after `since`. Folders are not pruned by their dated names: a resumed session keeps writing to
    /// the file of its original day.
    public func logFiles(for account: AgentAccount, modifiedSince since: Date, in environment: ProviderEnvironment) -> [URL] {
        let home = CodexProvider.home(for: account, in: environment)
        var found: [URL] = []
        for folder in ["sessions", "archived_sessions"] {
            Self.collectLogs(in: home.appendingPathComponent(folder), depth: 0, since: since,
                             files: environment.files, into: &found)
        }
        return found.sorted { $0.path < $1.path }
    }

    /// The sample a `token_count` event carries, or `nil` for every other line. See `CodexTokenLine`.
    public func sample(fromLine line: String) -> TokenSample? {
        CodexTokenLine.sample(fromLine: line)
    }

    /// The deepest folder level searched below each root. Sessions are filed as year, month and day folders.
    private static let maximumDepth = 4

    /// Adds the rollout logs directly in `folder`, then searches its sub-folders while `depth` is below the limit.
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
            if child.lastPathComponent.hasPrefix("rollout-"), child.pathExtension == "jsonl" {
                if let modified = files.modificationDate(of: child), modified >= since {
                    found.append(child)
                }
            } else if depth < maximumDepth {
                collectLogs(in: child, depth: depth + 1, since: since, files: files, into: &found)
            }
        }
    }
}
