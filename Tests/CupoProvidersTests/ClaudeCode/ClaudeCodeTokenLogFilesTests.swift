import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Which session logs the Claude Code reader lists: their folder depth, their extension, their modification date and
/// the folder they sit in. The file system is in memory, and no file is ever opened.
@Suite struct ClaudeCodeTokenLogFilesTests {
    private let reader = ClaudeCodeTokenLog()
    private let account = ClaudeCodeTestSupport.account()
    private let now = TestEnvironment.referenceNow
    private var since: Date { now.addingTimeInterval(-3_600) }
    private let projects = ClaudeCodeTokenLogTestSupport.projects

    /// The paths the reader lists for `parts`, in the order it returns them.
    private func listed(_ parts: TestParts, since start: Date? = nil) -> [String] {
        reader.logFiles(for: account, modifiedSince: start ?? since, in: parts.environment).map(\.path)
    }

    /// Stores an empty log at `relativePath` under the projects folder, modified just now.
    private func store(_ parts: TestParts, _ relativePath: String, modified: Date? = nil) {
        ClaudeCodeTokenLogTestSupport.writeLog(parts.files, relativePath, modified: modified ?? now)
    }

    // MARK: Folder depth

    @Test func aSessionLogDirectlyInAProjectFolderIsListed() {
        let parts = TestEnvironment.make()
        store(parts, "-Users-tester-app/6f9c.jsonl")
        #expect(listed(parts) == ["\(projects)/-Users-tester-app/6f9c.jsonl"])
    }

    @Test func aSubAgentLogFiveFoldersDownIsListed() {
        let parts = TestEnvironment.make()
        store(parts, "app/session/subagents/workflows/run/agent-1.jsonl")
        #expect(listed(parts) == ["\(projects)/app/session/subagents/workflows/run/agent-1.jsonl"])
    }

    @Test func aLogInTheSixthFolderLevelIsListedButASeventhIsNot() {
        let parts = TestEnvironment.make()
        store(parts, "a/b/c/d/e/f/six.jsonl")
        store(parts, "a/b/c/d/e/f/g/seven.jsonl")
        #expect(listed(parts) == ["\(projects)/a/b/c/d/e/f/six.jsonl"])
    }

    @Test func aLogDirectlyInTheProjectsFolderIsListed() {
        let parts = TestEnvironment.make()
        store(parts, "root.jsonl")
        #expect(listed(parts) == ["\(projects)/root.jsonl"])
    }

    // MARK: Name and extension

    @Test func onlyJSONLFilesAreListed() {
        let parts = TestEnvironment.make()
        store(parts, "app/session.jsonl")
        store(parts, "app/session.json")
        store(parts, "app/session.jsonl.bak")
        store(parts, "app/notes.txt")
        store(parts, "app/.DS_Store")
        #expect(listed(parts) == ["\(projects)/app/session.jsonl"])
    }

    @Test func aFileOutsideTheProjectsFolderIsNeverListed() {
        let parts = TestEnvironment.make()
        parts.files.setFile(URL(fileURLWithPath: "/Users/tester/.claude/history.jsonl"), "", modified: now)
        parts.files.setFile(URL(fileURLWithPath: "/Users/tester/.codex/sessions/rollout-x.jsonl"), "", modified: now)
        #expect(listed(parts).isEmpty)
    }

    // MARK: Modification date

    @Test func aLogModifiedBeforeTheStartIsNotListed() {
        let parts = TestEnvironment.make()
        store(parts, "app/old.jsonl", modified: since.addingTimeInterval(-1))
        #expect(listed(parts).isEmpty)
    }

    @Test func aLogModifiedExactlyAtTheStartIsListed() {
        let parts = TestEnvironment.make()
        store(parts, "app/edge.jsonl", modified: since)
        #expect(listed(parts) == ["\(projects)/app/edge.jsonl"])
    }

    // MARK: Missing folders and order

    @Test func aMissingProjectsFolderHoldsNoLogs() {
        let parts = TestEnvironment.make()
        #expect(listed(parts).isEmpty)
    }

    @Test func theListIsSortedByPath() {
        let parts = TestEnvironment.make()
        store(parts, "zeta/b.jsonl")
        store(parts, "alpha/a.jsonl")
        store(parts, "alpha/sub/deeper.jsonl")
        #expect(listed(parts) == [
            "\(projects)/alpha/a.jsonl",
            "\(projects)/alpha/sub/deeper.jsonl",
            "\(projects)/zeta/b.jsonl",
        ])
    }

    // MARK: Cost

    @Test func theFolderTreeIsReadWithoutOpeningAnyFile() {
        let parts = TestEnvironment.make()
        store(parts, "app/session.jsonl")
        store(parts, "app/session/subagents/workflows/run/agent.jsonl")
        let counter = FileContentReadCounter(parts.files)
        let environment = ProviderEnvironment(
            http: parts.http, files: counter, keychain: parts.keychain, processes: parts.processes,
            homeDirectory: TestEnvironment.home, now: { now }
        )

        let found = reader.logFiles(for: account, modifiedSince: since, in: environment)

        #expect(found.count == 2)
        #expect(counter.contentReads == 0)
    }
}
