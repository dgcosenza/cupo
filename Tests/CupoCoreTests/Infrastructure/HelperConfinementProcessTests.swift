import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// The confinement applied to real processes under `/usr/bin/sandbox-exec`: refused access without a dialog, readable
/// metadata, a root working directory and environment for every child, and the conversation and timeout behaviour that
/// must not change (E2.1, end to end).
///
/// Only `/bin` and `/usr/bin` tools run, and only inside a temporary folder that each test creates and removes. A
/// protected folder is named inside a shell script rather than as a direct absolute argument: rule 2(b) leaves out the
/// folder of every absolute argument, so a path given that way is not protected by design.
@Suite(.serialized) struct HelperConfinementProcessTests {
    private let shell = URL(fileURLWithPath: "/bin/sh")
    private let cat = URL(fileURLWithPath: "/bin/cat")

    /// A runner confined for `home`, protecting `folders`, each in both of its spellings: as given, and physical.
    private func confinedRunner(home: URL, protecting folders: [URL]) -> LiveProcessRunner {
        var spellings: [URL] = []
        for folder in folders {
            let physical = URL(fileURLWithPath: HelperPaths.resolved(folder.path), isDirectory: true)
            for spelling in [folder, physical]
            where !spellings.contains(where: { HelperPaths.canonical($0.path) == HelperPaths.canonical(spelling.path) }) {
                spellings.append(spelling)
            }
        }
        return LiveProcessRunner(confinement: HelperConfinement(protectedDirectories: spellings), home: home)
    }

    private func text(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
    }

    @Test func readingAFileInAProtectedFolderIsRefusedWithoutOutput() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let secret = try scratch.file("protected/secret.txt", "fixture-secret\n")
        let runner = confinedRunner(home: scratch.root, protecting: [protected])

        let output = try await runner.run(executable: shell, arguments: ["-c", "/bin/cat '\(secret.path)'"],
                                          stdin: nil, timeout: 10)

        #expect(output.exitCode != 0)
        #expect(output.stdout.isEmpty)
        #expect(text(output.stderr).contains("Operation not permitted"))
    }

    @Test func listingAProtectedFolderIsRefused() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        try scratch.file("protected/secret.txt", "fixture-secret\n")
        let runner = confinedRunner(home: scratch.root, protecting: [protected])

        let output = try await runner.run(executable: shell, arguments: ["-c", "/bin/ls '\(protected.path)'"],
                                          stdin: nil, timeout: 10)

        #expect(output.exitCode != 0)
        #expect(output.stdout.isEmpty)
        #expect(text(output.stderr).contains("Operation not permitted"))
    }

    @Test func creatingAFileInAProtectedFolderIsRefusedAndCreatesNothing() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let runner = confinedRunner(home: scratch.root, protecting: [protected])
        let created = protected.appending(path: "new.txt")

        let output = try await runner.run(executable: shell, arguments: ["-c", "/usr/bin/touch '\(created.path)'"],
                                          stdin: nil, timeout: 10)

        #expect(output.exitCode != 0)
        #expect(text(output.stderr).contains("Operation not permitted"))
        #expect(!FileManager.default.fileExists(atPath: created.path))
    }

    @Test func metadataOfAFileInAProtectedFolderStaysReadable() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let secret = try scratch.file("protected/secret.txt", "fixture-secret\n")
        let size = try Data(contentsOf: secret).count
        let runner = confinedRunner(home: scratch.root, protecting: [protected])

        let output = try await runner.run(executable: shell, arguments: ["-c", "/usr/bin/stat -f %z '\(secret.path)'"],
                                          stdin: nil, timeout: 10)

        #expect(output.exitCode == 0)
        #expect(text(output.stdout).trimmingCharacters(in: .whitespacesAndNewlines) == String(size))
    }

    @Test func aFileOutsideTheProtectedFolderIsRead() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let outside = try scratch.file("open.txt", "public\n")
        let runner = confinedRunner(home: scratch.root, protecting: [protected])

        let output = try await runner.run(executable: cat, arguments: [outside.path], stdin: nil, timeout: 10)

        #expect(output.exitCode == 0)
        #expect(output.stdoutString == "public\n")
    }

    @Test func theOtherSpellingOfAProtectedFolderIsRefusedToo() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let secret = try scratch.file("protected/secret.txt", "fixture-secret\n")
        let resolved = URL(fileURLWithPath: HelperPaths.resolved(secret.path))
        let runner = confinedRunner(home: scratch.root, protecting: [protected])

        let output = try await runner.run(executable: shell, arguments: ["-c", "/bin/cat '\(resolved.path)'"],
                                          stdin: nil, timeout: 10)

        #expect(output.exitCode != 0)
        #expect(output.stdout.isEmpty)
        #expect(text(output.stderr).contains("Operation not permitted"))
    }

    @Test func aLinkFromHomeIntoAProtectedFolderKeepsThatFolderReadableForTheTool() async throws {
        // The Codex case of rule 2(c): ~/.codex lives in ~/Documents, so the tool must still read it. Downloads stays
        // protected in the same confinement, so the sandbox is active for this run.
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let documents = try scratch.folder("Documents")
        let downloads = try scratch.folder("Downloads")
        try scratch.file("Documents/codex/auth.json", "fixture-token\n")
        try scratch.file("Downloads/secret.txt", "fixture-secret\n")
        try scratch.link(".codex", to: documents.appending(path: "codex", directoryHint: .isDirectory))
        let runner = confinedRunner(home: scratch.root, protecting: [documents, downloads])

        let linked = try await runner.run(
            executable: shell,
            arguments: ["-c", "/bin/cat '\(scratch.root.path)/.codex/auth.json'"],
            stdin: nil, timeout: 10)
        let denied = try await runner.run(
            executable: shell,
            arguments: ["-c", "/bin/cat '\(downloads.path)/secret.txt'"],
            stdin: nil, timeout: 10)

        #expect(linked.exitCode == 0)
        #expect(linked.stdoutString == "fixture-token\n")
        #expect(denied.exitCode != 0)
        #expect(denied.stdout.isEmpty)
    }

    @Test func anAbsoluteArgumentLeavesItsFolderReadable() async throws {
        // Rule 2(b): a folder that a command names in an absolute argument is one the command legitimately needs. Downloads
        // stays protected in the same confinement, so the sandbox is active for this run.
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let downloads = try scratch.folder("Downloads")
        let secret = try scratch.file("protected/secret.txt", "fixture-secret\n")
        let other = try scratch.file("Downloads/other.txt", "fixture-other\n")
        let runner = confinedRunner(home: scratch.root, protecting: [protected, downloads])

        let named = try await runner.run(executable: cat, arguments: [secret.path], stdin: nil, timeout: 10)
        let denied = try await runner.run(executable: shell, arguments: ["-c", "/bin/cat '\(other.path)'"],
                                          stdin: nil, timeout: 10)

        #expect(named.exitCode == 0)
        #expect(named.stdoutString == "fixture-secret\n")
        #expect(denied.exitCode != 0)
    }

    @Test func aMissingLauncherRunsTheToolUnconfined() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let secret = try scratch.file("protected/secret.txt", "fixture-secret\n")
        let confinement = HelperConfinement(
            protectedDirectories: [protected],
            launcher: URL(fileURLWithPath: "/nonexistent/cupo-sandbox-exec"))
        let runner = LiveProcessRunner(confinement: confinement, home: scratch.root)

        let output = try await runner.run(executable: shell, arguments: ["-c", "/bin/cat '\(secret.path)'"],
                                          stdin: nil, timeout: 10)

        #expect(output.exitCode == 0)
        #expect(output.stdoutString == "fixture-secret\n")
    }

    @Test func aFolderNameWithAQuoteAndABackslashGivesAProfileTheSandboxAccepts() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let odd = try scratch.folder(#"we"ird\name"#)
        let secret = try scratch.file(#"we"ird\name/secret.txt"#, "fixture-secret\n")
        let runner = confinedRunner(home: scratch.root, protecting: [odd])

        let output = try await runner.run(executable: shell, arguments: ["-c", "/bin/cat '\(secret.path)'"],
                                          stdin: nil, timeout: 10)

        // A profile the sandbox cannot parse would stop the command before `cat` ran, with no "Operation not permitted".
        #expect(output.exitCode != 0)
        #expect(text(output.stderr).contains("Operation not permitted"))
    }

    @Test func theWorkingDirectoryOfEveryChildIsRoot() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let runners = [
            confinedRunner(home: scratch.root, protecting: [protected]),
            LiveProcessRunner(confinement: nil, home: scratch.root),
        ]
        for runner in runners {
            let output = try await runner.run(executable: URL(fileURLWithPath: "/bin/pwd"), arguments: [], stdin: nil, timeout: 10)
            #expect(output.exitCode == 0)
            #expect(output.stdoutString == "/\n")
        }
    }

    @Test func theEnvironmentOfEveryChildHasRootAsPWDAndNoOLDPWD() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let runner = confinedRunner(home: scratch.root, protecting: [protected])

        let output = try await runner.run(executable: URL(fileURLWithPath: "/usr/bin/env"), arguments: [], stdin: nil, timeout: 10)

        let lines = output.stdoutString.split(separator: "\n").map(String.init)
        #expect(output.exitCode == 0)
        #expect(lines.contains("PWD=/"))
        #expect(!lines.contains { $0.hasPrefix("OLDPWD=") })
    }

    @Test func aConversationWithCatStillEchoesItsLinesWhenConfined() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let runner = confinedRunner(home: scratch.root, protecting: [protected])

        let lines = try await runner.converse(
            executable: cat,
            arguments: [],
            stdinLines: ["alpha", "beta", "gamma"],
            timeout: 10,
            isComplete: { $0 == "beta" }
        )

        #expect(lines == ["alpha", "beta"])
    }

    @Test func theRunnerOfTheAppConfinesItsChildrenForTheRealHomeFolder() {
        // Only the stored home folder and the confinement built from it are compared. The listing of the real home folder
        // is never read, because the children of the test run are not started here.
        let runner = LiveProcessRunner()
        let home = FileManager.default.homeDirectoryForCurrentUser
        #expect(runner.home == home)
        #expect(runner.confinement == HelperConfinement.standard(home: home))
    }

    @Test func theTimeoutMessageStillNamesTheOriginalTool() async throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let protected = try scratch.folder("protected")
        let runner = confinedRunner(home: scratch.root, protecting: [protected])
        let sleep = URL(fileURLWithPath: "/bin/sleep")

        do {
            _ = try await runner.run(executable: sleep, arguments: ["30"], stdin: nil, timeout: 0.5)
            Issue.record("run returned instead of timing out")
        } catch let error as ProviderError {
            #expect(error == .network("sleep did not finish in time."))
        }
    }
}
