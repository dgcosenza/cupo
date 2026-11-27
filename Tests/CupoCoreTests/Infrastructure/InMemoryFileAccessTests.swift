import Foundation
import Testing
import CupoCore
import CupoTestSupport

@Suite struct InMemoryFileAccessTests {
    private let home = URL(fileURLWithPath: "/Users/tester")

    /// `true` when `body` throws.
    private func throwsError(_ body: () throws -> Void) -> Bool {
        do {
            try body()
            return false
        } catch {
            return true
        }
    }

    @Test func storesTextAndBinaryFiles() throws {
        let files = InMemoryFileAccess()
        let text = home.appendingPathComponent(".codex/auth.json")
        files.setFile(text, "{\"token\":\"fake-token\"}")
        let binary = home.appendingPathComponent("blob.bin")
        files.setFile(binary, data: Data([0, 1, 2]))

        let observed1 = try files.contents(of: text)
        #expect(observed1 == Data("{\"token\":\"fake-token\"}".utf8))
        let observed2 = try files.contents(of: binary)
        #expect(observed2 == Data([0, 1, 2]))
    }

    @Test func writingAgainReplacesTheContents() throws {
        let files = InMemoryFileAccess()
        let file = home.appendingPathComponent("note.txt")
        files.setFile(file, "one")
        files.setFile(file, "two")
        let observed3 = try files.contents(of: file)
        #expect(observed3 == Data("two".utf8))
    }

    @Test func pathsAreNormalizedBeforeLookup() throws {
        let files = InMemoryFileAccess()
        files.setFile(URL(fileURLWithPath: "/Users/tester/./x/../y.txt"), "y")
        let observed4 = try files.contents(of: home.appendingPathComponent("y.txt"))
        #expect(observed4 == Data("y".utf8))
    }

    @Test func missingFilesThrowAndDoNotExist() {
        let files = InMemoryFileAccess()
        let absent = home.appendingPathComponent("absent")
        let failed5 = throwsError { _ = try files.contents(of: absent) }
        #expect(failed5)
        #expect(!files.fileExists(at: absent))
    }

    @Test func directoriesExistImplicitlyForStoredFiles() {
        let files = InMemoryFileAccess()
        files.setFile(home.appendingPathComponent(".codex/auth.json"), "x")
        #expect(files.fileExists(at: home.appendingPathComponent(".codex")))
        #expect(files.fileExists(at: home))
        #expect(files.fileExists(at: URL(fileURLWithPath: "/")))
        #expect(!files.fileExists(at: home.appendingPathComponent("other")))
        let failed6 = throwsError { _ = try files.contents(of: home.appendingPathComponent(".codex")) }
        #expect(failed6)
    }

    @Test func contentsOfDirectoryListsDirectChildrenSorted() throws {
        let files = InMemoryFileAccess()
        let codex = home.appendingPathComponent(".codex")
        files.setFile(codex.appendingPathComponent("config.toml"), "b")
        files.setFile(codex.appendingPathComponent("auth.json"), "a")
        files.setFile(codex.appendingPathComponent("sessions/2026/one.jsonl"), "c")

        let children = try files.contentsOfDirectory(at: codex).map(\.lastPathComponent)

        #expect(children == ["auth.json", "config.toml", "sessions"])
        let failed7 = throwsError { _ = try files.contentsOfDirectory(at: home.appendingPathComponent("none")) }
        #expect(failed7)
        let failed8 = throwsError { _ = try files.contentsOfDirectory(at: codex.appendingPathComponent("auth.json")) }
        #expect(failed8)
    }

    @Test func modificationDateIsTheStoredDateOrNil() {
        let files = InMemoryFileAccess()
        let stamp = Date(timeIntervalSince1970: 1_791_734_000)
        files.setFile(home.appendingPathComponent("stamped.txt"), "x", modified: stamp)
        files.setFile(home.appendingPathComponent("default.txt"), "y")
        files.setFile(home.appendingPathComponent("dir/child.txt"), "z")

        #expect(files.modificationDate(of: home.appendingPathComponent("stamped.txt")) == stamp)
        #expect(files.modificationDate(of: home.appendingPathComponent("default.txt")) == Date(timeIntervalSince1970: 0))
        #expect(files.modificationDate(of: home.appendingPathComponent("absent")) == nil)
        #expect(files.modificationDate(of: home.appendingPathComponent("dir")) == nil)
    }

    @Test func symbolicLinksAreFollowedForReadsAndExistence() throws {
        let files = InMemoryFileAccess()
        let target = home.appendingPathComponent("alt/codex/auth.json")
        files.setFile(target, "fake-secret")
        let link = home.appendingPathComponent(".codex/auth.json")
        files.setSymlink(link, to: target)

        let observed9 = try files.contents(of: link)
        #expect(observed9 == Data("fake-secret".utf8))
        #expect(files.fileExists(at: link))
        #expect(files.resolvingSymlinks(in: link).path == target.path)
    }

    @Test func aWriteThroughADirectoryLinkLandsInTheLinkedDirectory() throws {
        let files = InMemoryFileAccess()
        files.setSymlink(home.appendingPathComponent(".codex"), to: home.appendingPathComponent("alt/codex"))
        files.setFile(home.appendingPathComponent(".codex/auth.json"), "linked")

        let observed10 = try files.contents(of: home.appendingPathComponent("alt/codex/auth.json"))
        #expect(observed10 == Data("linked".utf8))
        let observed11 = try files.contents(of: home.appendingPathComponent(".codex/auth.json"))
        #expect(observed11 == Data("linked".utf8))
        let observed12 = try files.contentsOfDirectory(at: home.appendingPathComponent("alt/codex")).map(\.lastPathComponent)
        #expect(observed12 == ["auth.json"])
    }

    @Test func danglingLinkDoesNotExist() {
        let files = InMemoryFileAccess()
        let link = home.appendingPathComponent("dangling")
        files.setSymlink(link, to: home.appendingPathComponent("gone"))
        #expect(!files.fileExists(at: link))
        let failed13 = throwsError { _ = try files.contents(of: link) }
        #expect(failed13)
    }

    @Test func symbolicLinkLoopsFailInsteadOfRecursing() {
        let files = InMemoryFileAccess()
        files.setSymlink(home.appendingPathComponent("a"), to: home.appendingPathComponent("b"))
        files.setSymlink(home.appendingPathComponent("b"), to: home.appendingPathComponent("a"))
        let failed14 = throwsError { _ = try files.contents(of: home.appendingPathComponent("a")) }
        #expect(failed14)
        #expect(!files.fileExists(at: home.appendingPathComponent("a")))
    }

    @Test func removeDeletesTheEntryAndEverythingBelowIt() {
        let files = InMemoryFileAccess()
        files.setFile(home.appendingPathComponent("dir/a.txt"), "a")
        files.setFile(home.appendingPathComponent("dir/sub/b.txt"), "b")
        files.setFile(home.appendingPathComponent("keep.txt"), "k")

        files.remove(home.appendingPathComponent("dir"))

        #expect(!files.fileExists(at: home.appendingPathComponent("dir")))
        #expect(!files.fileExists(at: home.appendingPathComponent("dir/a.txt")))
        #expect(files.fileExists(at: home.appendingPathComponent("keep.txt")))
    }

    @Test func concurrentWritesAreAllKept() async {
        let files = InMemoryFileAccess()
        let directory = URL(fileURLWithPath: "/Users/tester/many")
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<50 {
                group.addTask {
                    files.setFile(directory.appendingPathComponent("\(index).txt"), "x")
                }
            }
        }
        let observed15 = try? files.contentsOfDirectory(at: directory).count
        #expect(observed15 == 50)
    }
}
