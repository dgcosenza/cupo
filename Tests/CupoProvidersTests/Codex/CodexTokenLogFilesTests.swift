import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Which rollout logs the Codex reader lists: both session folders, the four-level depth, the file name, the
/// modification date and the home override. Folders are never pruned by their dated names, and no file is opened.
@Suite struct CodexTokenLogFilesTests {
    private let reader = CodexTokenLog()
    private let now = TestEnvironment.referenceNow
    private var since: Date { now.addingTimeInterval(-3_600) }
    private let home = CodexTokenLogTestSupport.home

    private func account(homePath: String? = nil) -> AgentAccount {
        CodexTestSupport.account(settings: homePath.map { [ProviderSettingKey.homePath: $0] } ?? [:])
    }

    /// The paths the reader lists for `parts`, in the order it returns them.
    private func listed(_ parts: TestParts, homePath: String? = nil, since start: Date? = nil) -> [String] {
        reader.logFiles(for: account(homePath: homePath), modifiedSince: start ?? since, in: parts.environment).map(\.path)
    }

    /// Stores an empty file at the absolute `path`, modified just now unless another date is given.
    private func store(_ parts: TestParts, _ path: String, modified: Date? = nil) {
        CodexTokenLogTestSupport.writeFile(parts.files, path, modified: modified ?? now)
    }

    // MARK: Folders

    @Test func aDatedSessionLogIsListed() {
        let parts = TestEnvironment.make()
        let path = "\(home)/sessions/2026/10/11/rollout-2026-10-11T15-50-00-TEST0001.jsonl"
        store(parts, path)
        #expect(listed(parts) == [path])
    }

    @Test func anArchivedSessionLogIsListed() {
        let parts = TestEnvironment.make()
        let path = "\(home)/archived_sessions/rollout-TEST0002.jsonl"
        store(parts, path)
        #expect(listed(parts) == [path])
    }

    @Test func bothFoldersAreSearchedAndTheListIsSortedByPath() {
        let parts = TestEnvironment.make()
        let session = "\(home)/sessions/2026/10/11/rollout-TEST0003.jsonl"
        let archived = "\(home)/archived_sessions/rollout-TEST0004.jsonl"
        store(parts, session)
        store(parts, archived)
        #expect(listed(parts) == [archived, session])
    }

    @Test func aLogAtTheRootOfTheSessionsFolderIsListed() {
        let parts = TestEnvironment.make()
        let path = "\(home)/sessions/rollout-root.jsonl"
        store(parts, path)
        #expect(listed(parts) == [path])
    }

    @Test func foldersFourLevelsDownAreSearchedButFiveLevelsAreNot() {
        let parts = TestEnvironment.make()
        let four = "\(home)/sessions/a/b/c/d/rollout-four.jsonl"
        store(parts, four)
        store(parts, "\(home)/sessions/a/b/c/d/e/rollout-five.jsonl")
        #expect(listed(parts) == [four])
    }

    @Test func aLogOutsideTheSessionFoldersIsNeverListed() {
        let parts = TestEnvironment.make()
        store(parts, "\(home)/history.jsonl")
        store(parts, "\(home)/state/rollout-TEST0005.jsonl")
        #expect(listed(parts).isEmpty)
    }

    // MARK: Names and extension

    @Test func onlyRolloutJSONLFilesAreListed() {
        let parts = TestEnvironment.make()
        let rollout = "\(home)/sessions/2026/10/11/rollout-TEST0006.jsonl"
        store(parts, rollout)
        store(parts, "\(home)/sessions/2026/10/11/history.jsonl")
        store(parts, "\(home)/sessions/2026/10/11/rollout-TEST0006.json")
        store(parts, "\(home)/sessions/2026/10/11/rollout-TEST0006.jsonl.bak")
        store(parts, "\(home)/sessions/2026/10/11/session-rollout-TEST0006.jsonl")
        #expect(listed(parts) == [rollout])
    }

    // MARK: Dates

    @Test func aResumedSessionIsFoundThroughItsModificationDateWhateverItsFolder() {
        // The session began on 20 September and keeps writing to that file, so only its modification date is recent.
        let parts = TestEnvironment.make()
        let path = "\(home)/sessions/2026/09/20/rollout-resumed.jsonl"
        store(parts, path)
        #expect(listed(parts) == [path])
    }

    @Test func aLogLastModifiedBeforeTheStartIsNotListed() {
        let parts = TestEnvironment.make()
        store(parts, "\(home)/sessions/2026/10/10/rollout-old.jsonl", modified: since.addingTimeInterval(-1))
        #expect(listed(parts).isEmpty)
    }

    @Test func aLogModifiedExactlyAtTheStartIsListed() {
        let parts = TestEnvironment.make()
        let path = "\(home)/sessions/2026/10/11/rollout-edge.jsonl"
        store(parts, path, modified: since)
        #expect(listed(parts) == [path])
    }

    // MARK: Home override

    @Test func theHomeOverrideReplacesTheDefaultHome() {
        let parts = TestEnvironment.make()
        let work = "/Users/tester/.codex-work/sessions/2026/10/11/rollout-work.jsonl"
        store(parts, work)
        store(parts, "\(home)/sessions/2026/10/11/rollout-default.jsonl")
        #expect(listed(parts, homePath: "/Users/tester/.codex-work") == [work])
    }

    @Test func aTildeInTheHomeOverrideIsExpanded() {
        let parts = TestEnvironment.make()
        let work = "/Users/tester/.codex-work/archived_sessions/rollout-work.jsonl"
        store(parts, work)
        #expect(listed(parts, homePath: "~/.codex-work") == [work])
    }

    @Test func aMissingCodexHomeHoldsNoLogs() {
        let parts = TestEnvironment.make()
        #expect(listed(parts).isEmpty)
    }

    // MARK: Cost

    @Test func theFolderTreeIsReadWithoutOpeningAnyFile() {
        let parts = TestEnvironment.make()
        store(parts, "\(home)/sessions/2026/10/11/rollout-a.jsonl")
        store(parts, "\(home)/archived_sessions/rollout-b.jsonl")
        let counter = FileContentReadCounter(parts.files)
        let environment = ProviderEnvironment(
            http: parts.http, files: counter, keychain: parts.keychain, processes: parts.processes,
            homeDirectory: TestEnvironment.home, now: { now }
        )

        let found = reader.logFiles(for: account(), modifiedSince: since, in: environment)

        #expect(found.count == 2)
        #expect(counter.contentReads == 0)
    }
}
