import Foundation
import Testing
@testable import CupoCore

/// The standard confinement of a home folder and the exact text of the profile it produces (E2.1, rules 1, 3 and 5).
@Suite struct HelperConfinementProfileTextTests {
    private let home = URL(fileURLWithPath: "/Users/tester")
    private let cat = URL(fileURLWithPath: "/bin/cat")

    /// The canonical paths of the folders `HelperConfinement.standard(home:)` protects, in order.
    private func standardPaths(_ home: URL) -> [String] {
        HelperConfinement.standard(home: home).protectedDirectories.map { HelperPaths.canonical($0.path) }
    }

    /// The two deny rules of one folder, written out as the specification gives them.
    private func rules(_ path: String) -> String {
        "(deny file-read-data (subpath \"\(path)\") (with no-report))(deny file-write* (subpath \"\(path)\") (with no-report))"
    }

    /// The profile for `/bin/cat notes.txt` under the standard confinement of `/Users/tester`, written out by hand.
    private let goldenProfile = """
        (version 1)(allow default)\
        (deny file-read-data (subpath "/Users/tester/Desktop") (with no-report))\
        (deny file-write* (subpath "/Users/tester/Desktop") (with no-report))\
        (deny file-read-data (subpath "/Users/tester/Documents") (with no-report))\
        (deny file-write* (subpath "/Users/tester/Documents") (with no-report))\
        (deny file-read-data (subpath "/Users/tester/Downloads") (with no-report))\
        (deny file-write* (subpath "/Users/tester/Downloads") (with no-report))\
        (deny file-read-data (subpath "/Users/tester/Movies") (with no-report))\
        (deny file-write* (subpath "/Users/tester/Movies") (with no-report))\
        (deny file-read-data (subpath "/Users/tester/Music") (with no-report))\
        (deny file-write* (subpath "/Users/tester/Music") (with no-report))\
        (deny file-read-data (subpath "/Users/tester/Pictures") (with no-report))\
        (deny file-write* (subpath "/Users/tester/Pictures") (with no-report))\
        (deny file-read-data (subpath "/Users/tester/Library/Mobile Documents") (with no-report))\
        (deny file-write* (subpath "/Users/tester/Library/Mobile Documents") (with no-report))\
        (deny file-read-data (subpath "/Users/tester/Library/CloudStorage") (with no-report))\
        (deny file-write* (subpath "/Users/tester/Library/CloudStorage") (with no-report))
        """

    @Test func theStandardConfinementListsTheEightPersonalFoldersInOrder() {
        #expect(standardPaths(home) == [
            "/Users/tester/Desktop",
            "/Users/tester/Documents",
            "/Users/tester/Downloads",
            "/Users/tester/Movies",
            "/Users/tester/Music",
            "/Users/tester/Pictures",
            "/Users/tester/Library/Mobile Documents",
            "/Users/tester/Library/CloudStorage",
        ])
    }

    @Test func aFolderThatDoesNotExistIsStillListedAndNoFolderAppearsTwice() {
        let paths = standardPaths(home)
        #expect(Set(paths).count == paths.count)
        #expect(paths.count == 8)
    }

    @Test func theProfileForAKnownCommandMatchesTheGoldenText() {
        let profile = HelperConfinement.standard(home: home).profile(forExecutable: cat, arguments: ["notes.txt"], home: home)
        #expect(profile == goldenProfile)
    }

    @Test func theProfileDeniesReadingDataAndWritingButNotMetadata() {
        let profile = HelperConfinement.standard(home: home).profile(forExecutable: cat, arguments: [], home: home) ?? ""
        #expect(profile.contains("(deny file-read-data (subpath \"/Users/tester/Downloads\") (with no-report))"))
        #expect(profile.contains("(deny file-write* (subpath \"/Users/tester/Downloads\") (with no-report))"))
        #expect(!profile.contains("file-read*"))
        #expect(!profile.contains("file-read-metadata"))
    }

    @Test func aBackslashAndADoubleQuoteInAFolderNameAreEscapedInThatOrder() {
        let oddHome = URL(fileURLWithPath: #"/Users/te"st\er"#)
        let profile = HelperConfinement.standard(home: oddHome).profile(forExecutable: cat, arguments: [], home: oddHome)
        // A backslash becomes two backslashes, and a double quote becomes a backslash and a quote.
        let escaped = #"/Users/te\"st\\er/Desktop"#
        #expect(profile?.contains("(deny file-read-data (subpath \"\(escaped)\") (with no-report))") == true)
        #expect(profile?.contains("(deny file-write* (subpath \"\(escaped)\") (with no-report))") == true)
    }

    @Test func theRemainingFoldersAppearInTheOrderOfTheConfinement() {
        let confinement = HelperConfinement(protectedDirectories: [
            home.appending(path: "Pictures", directoryHint: .isDirectory),
            home.appending(path: "Desktop", directoryHint: .isDirectory),
        ])
        let profile = confinement.profile(forExecutable: cat, arguments: [], home: home)
        #expect(profile == "(version 1)(allow default)" + rules("/Users/tester/Pictures") + rules("/Users/tester/Desktop"))
    }

    @Test func aFolderGivenTwiceIsDeniedOnce() {
        let downloads = home.appending(path: "Downloads", directoryHint: .isDirectory)
        let confinement = HelperConfinement(protectedDirectories: [downloads, downloads])
        let profile = confinement.profile(forExecutable: cat, arguments: [], home: home)
        #expect(profile == "(version 1)(allow default)" + rules("/Users/tester/Downloads"))
    }

    @Test func noFolderLeftToProtectGivesNoProfile() {
        let confinement = HelperConfinement(protectedDirectories: [])
        #expect(confinement.profile(forExecutable: cat, arguments: [], home: home) == nil)
    }

    @Test func aHomeFolderReachedThroughALinkListsEveryFolderInBothSpellings() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let real = try scratch.folder("real")
        try scratch.link("link", to: real)
        let linkedHome = scratch.root.appending(path: "link", directoryHint: .isDirectory)

        let paths = standardPaths(linkedHome)
        let linkedDocuments = HelperPaths.canonical(linkedHome.path) + "/Documents"
        let resolvedDocuments = HelperPaths.resolved(real.path) + "/Documents"
        #expect(paths.count == 16)
        #expect(paths.contains(linkedDocuments))
        #expect(paths.contains(resolvedDocuments))
    }

    @Test func aHomeFolderUnderVarIsListedInItsVarAndPrivateVarSpellings() throws {
        // The temporary folder lies under /var, a link to /private/var. Both spellings of every folder are protected, so the
        // sandbox matches whichever spelling the kernel reports.
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let literal = HelperPaths.canonical(scratch.root.path) + "/Documents"

        let paths = standardPaths(scratch.root)

        #expect(paths.count == 16)
        #expect(paths.contains(literal))
        #expect(paths.contains("/private" + literal))
    }
}
