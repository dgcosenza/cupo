import Foundation
import Testing
@testable import CupoCore

@Suite struct ToolSearchPathTests {
    /// A fresh home directory under the system temporary folder, so the nvm lookup reads a known tree.
    private func makeScratchHome() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupo-c1-home-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func directoriesFollowTheDocumentedOrder() {
        let home = URL(fileURLWithPath: "/Users/tester")
        let paths = ToolSearchPath.directories(home: home).map(\.path)
        #expect(paths == [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/Users/tester/.local/bin",
            "/Users/tester/bin",
            "/Users/tester/.grok/bin",
            "/Users/tester/.npm-global/bin",
            "/Users/tester/.bun/bin",
            "/Users/tester/.volta/bin",
            "/Users/tester/.cargo/bin",
            "/Users/tester/Library/pnpm",
            "/opt/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ])
    }

    @Test func theNewestNodeVersionIsNumericallyOrderedAndPrecedesTheSystemDirectories() throws {
        let home = try makeScratchHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let node = home.appendingPathComponent(".nvm/versions/node", isDirectory: true)
        for version in ["v9.11.0", "v20.1.0", "v100.0.0", "v18.2.0"] {
            try FileManager.default.createDirectory(
                at: node.appendingPathComponent(version).appendingPathComponent("bin", isDirectory: true),
                withIntermediateDirectories: true
            )
        }

        let paths = ToolSearchPath.directories(home: home).map(\.path)

        let newest = node.appendingPathComponent("v100.0.0").appendingPathComponent("bin").path
        let pnpm = home.appendingPathComponent("Library/pnpm").path
        let optLocal = "/opt/local/bin"
        #expect(paths.contains(newest))
        #expect(paths.firstIndex(of: newest) == paths.firstIndex(of: pnpm).map { $0 + 1 })
        #expect(paths.firstIndex(of: newest)! < paths.firstIndex(of: optLocal)!)
    }

    @Test func aNewerVersionWithoutABinDirectoryIsSkipped() throws {
        let home = try makeScratchHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let node = home.appendingPathComponent(".nvm/versions/node", isDirectory: true)
        try FileManager.default.createDirectory(
            at: node.appendingPathComponent("v200.0.0", isDirectory: true),
            withIntermediateDirectories: true
        )
        let older = node.appendingPathComponent("v18.2.0/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: older, withIntermediateDirectories: true)

        let paths = ToolSearchPath.directories(home: home).map(\.path)

        #expect(paths.contains(older.path))
    }

    @Test func childPATHListsTheSearchDirectoriesThenTheExistingPATH() {
        let home = URL(fileURLWithPath: "/Users/tester")
        let expected = ToolSearchPath.directories(home: home).map(\.path).joined(separator: ":") + ":/usr/bin:/bin"
        #expect(ToolSearchPath.childPATH(home: home, existing: "/usr/bin:/bin") == expected)
    }

    @Test func childPATHHasNoTrailingSeparatorWithoutAnExistingPATH() {
        let home = URL(fileURLWithPath: "/Users/tester")
        let path = ToolSearchPath.childPATH(home: home, existing: nil)
        #expect(path.hasSuffix("/sbin"))
        #expect(!path.hasSuffix(":"))
    }

    @Test func isExecutableFileRejectsDirectoriesAndMissingPaths() {
        #expect(ToolSearchPath.isExecutableFile(URL(fileURLWithPath: "/bin")) == false)
        #expect(ToolSearchPath.isExecutableFile(URL(fileURLWithPath: "/bin/sh")) == true)
        #expect(ToolSearchPath.isExecutableFile(URL(fileURLWithPath: "/nonexistent/sh")) == false)
    }
}
