import Foundation
import Testing
@testable import CupoCore

/// The command line that starts a tool confined, and the cases in which the tool runs unchanged (E2.1, rules 4 and 5).
@Suite struct HelperConfinementCommandTests {
    private let cat = URL(fileURLWithPath: "/bin/cat")

    @Test func theCommandRunsTheLauncherWithTheProfileThenTheExecutableAndItsArguments() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let confinement = HelperConfinement(protectedDirectories: [scratch.root.appending(path: "Downloads", directoryHint: .isDirectory)])
        let profile = confinement.profile(forExecutable: cat, arguments: ["x"], home: scratch.root) ?? ""

        let command = confinement.command(executable: cat, arguments: ["x"], home: scratch.root)

        #expect(command.executable == URL(fileURLWithPath: "/usr/bin/sandbox-exec"))
        #expect(command.arguments == ["-p", profile, "/bin/cat", "x"])
    }

    @Test func theCommandIsUnchangedWhenNoFolderIsLeftToProtect() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let documents = scratch.root.appending(path: "Documents", directoryHint: .isDirectory)
        let tool = try scratch.script("Documents/tool", "exit 0")
        let confinement = HelperConfinement(protectedDirectories: [documents])

        let command = confinement.command(executable: tool, arguments: ["-v"], home: scratch.root)

        #expect(command.executable == tool)
        #expect(command.arguments == ["-v"])
    }

    @Test func theCommandIsUnchangedWhenTheExecutableIsMissingSoItStillFailsToStart() throws {
        // Wrapped, the launcher would start and fail on the tool's behalf, and the caller would not see "not installed".
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let missing = URL(fileURLWithPath: "/nonexistent/cupo-tool")
        let confinement = HelperConfinement(
            protectedDirectories: [scratch.root.appending(path: "Downloads", directoryHint: .isDirectory)])

        let command = confinement.command(executable: missing, arguments: ["x"], home: scratch.root)

        #expect(command.executable == missing)
        #expect(command.arguments == ["x"])
    }

    @Test func theCommandIsUnchangedWhenTheLauncherIsMissing() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let confinement = HelperConfinement(
            protectedDirectories: [scratch.root.appending(path: "Downloads", directoryHint: .isDirectory)],
            launcher: URL(fileURLWithPath: "/nonexistent/cupo-sandbox-exec"))

        let command = confinement.command(executable: cat, arguments: ["x"], home: scratch.root)

        #expect(command.executable == cat)
        #expect(command.arguments == ["x"])
    }

    @Test func theCommandIsUnchangedWhenTheLauncherIsAFolder() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let confinement = HelperConfinement(
            protectedDirectories: [scratch.root.appending(path: "Downloads", directoryHint: .isDirectory)],
            launcher: URL(fileURLWithPath: "/usr/bin"))

        let command = confinement.command(executable: cat, arguments: ["x"], home: scratch.root)

        #expect(command.executable == cat)
        #expect(command.arguments == ["x"])
    }

    @Test func theCommandIsUnchangedWhenTheLauncherIsNotExecutable() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let launcher = try scratch.file("sandbox-exec", "not a program")
        let confinement = HelperConfinement(
            protectedDirectories: [scratch.root.appending(path: "Downloads", directoryHint: .isDirectory)],
            launcher: launcher)

        let command = confinement.command(executable: cat, arguments: ["x"], home: scratch.root)

        #expect(command.executable == cat)
        #expect(command.arguments == ["x"])
    }

    @Test func theStandardConfinementUsesTheSystemLauncher() {
        #expect(HelperConfinement.standard(home: URL(fileURLWithPath: "/Users/tester")).launcher
                == URL(fileURLWithPath: "/usr/bin/sandbox-exec"))
    }
}

/// The path arithmetic under the confinement: canonical spellings, whole-component containment, the arguments that name a
/// path, and the symbolic links directly in the home folder.
@Suite struct HelperPathsTests {
    @Test func containmentComparesWholeComponentsNotStringPrefixes() {
        #expect(HelperPaths.isInside("/Users/a/Documents", "/Users/a/Documents"))
        #expect(HelperPaths.isInside("/Users/a/Documents/x/y.txt", "/Users/a/Documents"))
        #expect(!HelperPaths.isInside("/Users/a/Documents2/x", "/Users/a/Documents"))
        #expect(!HelperPaths.isInside("/Users/a", "/Users/a/Documents"))
        #expect(!HelperPaths.isInside("/Users/b/Documents/x", "/Users/a/Documents"))
    }

    @Test func containmentIgnoresCaseLikeTheDefaultFileSystem() {
        #expect(HelperPaths.isInside("/Users/a/documents/x", "/Users/a/Documents"))
    }

    @Test func aCanonicalPathHasNoTrailingSlashOrDotSegments() {
        #expect(HelperPaths.canonical("/a/b/./c/") == "/a/b/c")
        #expect(HelperPaths.canonical("/") == "/")
    }

    @Test func namedPathsTakeAbsoluteArgumentsAndTheValuesOfNameEqualsPathArguments() {
        let arguments = ["-c", "/usr/bin/tool", "CODEX_HOME=/Users/a/codex", "B=relative", "=/empty-name",
                         "a/b=/with-slash", "--flag", "x=/Users/a/y=z"]
        #expect(HelperPaths.namedPaths(in: arguments) == ["/usr/bin/tool", "/Users/a/codex", "/Users/a/y=z"])
    }

    @Test func linkDestinationsAreTheResolvedTargetsOfSymbolicLinksDirectlyInHome() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let target = try scratch.folder("dotfiles/codex")
        try scratch.link(".codex", to: target)
        try scratch.link("visible-link", to: target)
        try scratch.file("plain.txt", "not a link")
        try scratch.folder("Plain")
        try scratch.link("Nested/inner", to: target)

        let destinations = HelperPaths.linkDestinations(in: scratch.root, fileManager: .default)

        // The destinations are reported in physical spelling, as the temporary folder is reached through /var.
        #expect(Set(destinations) == [HelperPaths.resolved(target.path)])
        #expect(destinations.count == 2)
    }

    @Test func linkDestinationsOfAMissingHomeAreEmpty() {
        let missing = URL(fileURLWithPath: "/nonexistent/cupo-home")
        #expect(HelperPaths.linkDestinations(in: missing, fileManager: .default).isEmpty)
    }

    @Test func aCanonicalPathAppliesDotDotLexicallyAndDropsEmptyComponents() {
        #expect(HelperPaths.canonical("/a/b/../c") == "/a/c")
        #expect(HelperPaths.canonical("/a//b/./c/") == "/a/b/c")
        #expect(HelperPaths.canonical("/../..") == "/")
    }

    @Test func aResolvedPathIsThePhysicalOneEvenForTheTemporaryFolder() throws {
        // On macOS the temporary folder lies under /var, which is a link to /private/var. The kernel reports the physical
        // spelling, and the sandbox matches it, so the profile must name it too.
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let folder = scratch.root.path
        #expect(folder.hasPrefix("/var/"))
        #expect(HelperPaths.resolved(folder) == "/private" + folder)
    }

    @Test func aResolvedPathKeepsTheTailOfAPathThatDoesNotExist() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let missing = scratch.root.path + "/not-yet/created/x.txt"
        #expect(HelperPaths.resolved(missing) == "/private" + missing)
    }
}
