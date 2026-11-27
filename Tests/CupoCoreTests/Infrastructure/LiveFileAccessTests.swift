import Foundation
import Testing
@testable import CupoCore

@Suite struct LiveFileAccessTests {
    /// A fresh directory under the system temporary folder. Never the home directory.
    private func makeScratchDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-c1-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// `true` when `body` throws.
    private func throwsError(_ body: () throws -> Void) -> Bool {
        do {
            try body()
            return false
        } catch {
            return true
        }
    }

    @Test func readsTheBytesOfAFile() throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("auth.json")
        try Data("{\"ok\":true}".utf8).write(to: file)

        let observed1 = try LiveFileAccess().contents(of: file)
        #expect(observed1 == Data("{\"ok\":true}".utf8))
    }

    @Test func missingFileAndDirectoryThrowWhenRead() throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let files = LiveFileAccess()

        let failed2 = throwsError { _ = try files.contents(of: scratch.appendingPathComponent("absent.json")) }
        #expect(failed2)
        let failed3 = throwsError { _ = try files.contents(of: scratch) }
        #expect(failed3)
    }

    @Test func fileExistsFollowsSymbolicLinks() throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let target = scratch.appendingPathComponent("target.txt")
        try Data("x".utf8).write(to: target)
        let link = scratch.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let dangling = scratch.appendingPathComponent("dangling.txt")
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: scratch.appendingPathComponent("nowhere.txt"))
        let files = LiveFileAccess()

        #expect(files.fileExists(at: target))
        #expect(files.fileExists(at: scratch))
        #expect(files.fileExists(at: link))
        #expect(!files.fileExists(at: dangling))
        #expect(!files.fileExists(at: scratch.appendingPathComponent("absent")))
    }

    @Test func contentsOfDirectoryListsHiddenFilesAndOnlyDirectChildren() throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let directory = scratch.appendingPathComponent(".codex", isDirectory: true)
        let sessions = directory.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: directory.appendingPathComponent("auth.json"))
        try Data("b".utf8).write(to: directory.appendingPathComponent(".config"))
        try Data("c".utf8).write(to: sessions.appendingPathComponent("grandchild.jsonl"))

        let names = try LiveFileAccess().contentsOfDirectory(at: directory).map(\.lastPathComponent).sorted()

        #expect(names == [".config", "auth.json", "sessions"])
    }

    @Test func contentsOfMissingDirectoryThrows() throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let failed4 = throwsError { _ = try LiveFileAccess().contentsOfDirectory(at: scratch.appendingPathComponent("absent")) }
        #expect(failed4)
    }

    @Test func modificationDateComesFromTheFileSystem() throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("stamp.txt")
        try Data().write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_791_734_000)], ofItemAtPath: file.path)
        let files = LiveFileAccess()

        let modified = files.modificationDate(of: file)
        #expect(abs((modified?.timeIntervalSince1970 ?? 0) - 1_791_734_000) < 1)
        #expect(files.modificationDate(of: scratch.appendingPathComponent("absent")) == nil)
    }

    @Test func resolvingSymlinksReturnsTheTargetPath() throws {
        let scratch = try makeScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let target = scratch.appendingPathComponent("target.txt")
        try Data("x".utf8).write(to: target)
        let link = scratch.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let resolved = LiveFileAccess().resolvingSymlinks(in: link)

        #expect(resolved.path == target.resolvingSymlinksInPath().path)
    }

    /// The wiring check: the live environment resolves `~` against the home directory it is given, and never against a fixed one.
    @Test func liveEnvironmentUsesTheHomeDirectoryItIsGiven() {
        let home = URL(fileURLWithPath: "/Users/fixture-home", isDirectory: true)
        let environment = ProviderEnvironment.live(homeDirectory: home)
        #expect(environment.homeDirectory == home)
        #expect(environment.expandingTilde("~/.claude").path == "/Users/fixture-home/.claude")
    }
}
