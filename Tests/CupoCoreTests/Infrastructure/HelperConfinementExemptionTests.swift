import Foundation
import Testing
@testable import CupoCore

/// The folders a command legitimately needs stay out of its profile (E2.1, rule 2), and "lies inside" compares whole
/// path components. Every case uses real folders and, where the rule needs one, a real symbolic link.
@Suite struct HelperConfinementExemptionTests {
    private let cat = URL(fileURLWithPath: "/bin/cat")

    /// The two deny rules of one folder, written out as the specification gives them.
    private func rules(_ path: String) -> String {
        "(deny file-read-data (subpath \"\(path)\") (with no-report))(deny file-write* (subpath \"\(path)\") (with no-report))"
    }

    private let header = "(version 1)(allow default)"

    /// The canonical path of a folder under the scratch root, as the profile spells it.
    private func canonical(_ scratch: HelperTestScratch, _ relativePath: String) -> String {
        HelperPaths.canonical(scratch.root.appending(path: relativePath, directoryHint: .isDirectory).path)
    }

    /// A confinement of Desktop, Downloads and Documents under the scratch root, in that order.
    private func threeFolders(_ scratch: HelperTestScratch) -> HelperConfinement {
        HelperConfinement(protectedDirectories: ["Desktop", "Downloads", "Documents"].map {
            scratch.root.appending(path: $0, directoryHint: .isDirectory)
        })
    }

    @Test func anExecutableInsideAProtectedFolderLeavesThatFolderOut() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let tool = try scratch.script("Downloads/tools/fetch", "exec /bin/cat \"$@\"")

        let profile = threeFolders(scratch).profile(forExecutable: tool, arguments: [], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Documents")))
    }

    @Test func anAbsoluteArgumentInsideAProtectedFolderLeavesThatFolderOut() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let notes = scratch.root.appending(path: "Documents/notes.txt")

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: [notes.path], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads")))
    }

    @Test func aNameEqualsAbsolutePathArgumentLeavesItsFolderOut() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let codexHome = "CODEX_HOME=" + scratch.root.appending(path: "Documents/codex").path

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: [codexHome], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads")))
    }

    @Test func aNameEqualsRelativeValueLeavesNothingOut() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: ["CODEX_HOME=Documents/codex"], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads"))
                + rules(canonical(scratch, "Documents")))
    }

    @Test func aPathThatOnlyStartsWithTheNameOfAProtectedFolderDoesNotLeaveItOut() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let sibling = scratch.root.appending(path: "Documents2/x.txt").path

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: [sibling], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads"))
                + rules(canonical(scratch, "Documents")))
    }

    @Test func aPathAboveAProtectedFolderDoesNotLeaveItOut() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: [scratch.root.path], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads"))
                + rules(canonical(scratch, "Documents")))
    }

    @Test func aFolderNamedInDifferentCaseIsStillTheSameFolder() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let lowercase = scratch.root.appending(path: "documents/notes.txt").path

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: [lowercase], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads")))
    }

    @Test func aSymbolicLinkInHomeLeavesItsDestinationFolderOut() throws {
        // A user who keeps ~/.codex in ~/Documents/dotfiles needs the Documents folder for the Codex agent.
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let codex = try scratch.folder("Documents/dotfiles/codex")
        try scratch.link(".codex", to: codex)

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: [], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads")))
    }

    @Test func aSymbolicLinkInHomeToAnUnprotectedFolderLeavesNothingOut() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let config = try scratch.folder("Projects/config")
        try scratch.link(".config", to: config)

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: [], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads"))
                + rules(canonical(scratch, "Documents")))
    }

    @Test func aLinkThatIsNotAChildOfHomeLeavesNothingOut() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let codex = try scratch.folder("Documents/dotfiles/codex")
        try scratch.link("Projects/codex-link", to: codex)

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: [], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads"))
                + rules(canonical(scratch, "Documents")))
    }

    @Test func aNeededFolderReachedThroughALinkedHomeIsLeftOutUnderBothSpellings() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let real = try scratch.folder("real")
        try scratch.link("link", to: real)
        let linkedHome = scratch.root.appending(path: "link", directoryHint: .isDirectory)
        // The command names the folder in its resolved spelling, the confinement lists both spellings.
        let resolvedDocuments = real.appending(path: "Documents/notes.txt").path
        let confinement = HelperConfinement.standard(home: linkedHome)

        let profile = confinement.profile(forExecutable: cat, arguments: [resolvedDocuments], home: linkedHome)

        // Both spellings of Documents are left out; every other entry of the standard list stays, in its order.
        let remaining = confinement.protectedDirectories.map { HelperPaths.canonical($0.path) }.filter { !$0.hasSuffix("/Documents") }
        #expect(remaining.count == 14)
        #expect(profile == header + remaining.map(rules).joined())
    }

    @Test func aSymbolicLinkToAnExecutableInsideAProtectedFolderLeavesThatFolderOut() throws {
        // Rule 2(a): the executable counts where its links lead, so a link from an unprotected folder into Downloads
        // still leaves Downloads out, and the link itself is not a direct child of home.
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let tool = try scratch.script("Downloads/tools/fetch", "exec /bin/cat \"$@\"")
        try scratch.link("bin/fetch", to: tool)
        let link = scratch.root.appending(path: "bin/fetch")

        let profile = threeFolders(scratch).profile(forExecutable: link, arguments: [], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Documents")))
    }

    @Test func aSymbolicLinkInAnArgumentLeavesTheFolderItLeadsToOut() throws {
        // Rule 2(b): an absolute argument is resolved too, so a link named in an unprotected folder still needs Documents.
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let notes = try scratch.file("Documents/notes.txt", "fixture\n")
        try scratch.link("Projects/notes.txt", to: notes)
        let link = scratch.root.appending(path: "Projects/notes.txt")

        let profile = threeFolders(scratch).profile(forExecutable: cat, arguments: [link.path], home: scratch.root)

        #expect(profile == header + rules(canonical(scratch, "Desktop")) + rules(canonical(scratch, "Downloads")))
    }

    @Test func aLinkThatIsItselfAProtectedFolderExemptsNothing() throws {
        // ~/Downloads is a link to a folder on another disk. That folder is the protected Downloads folder, so the profile
        // keeps both spellings of it: the literal one under the home folder and the physical one of the link’s destination.
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let home = try scratch.folder("home")
        let elsewhere = try scratch.folder("elsewhere/Downloads")
        try scratch.link("home/Downloads", to: elsewhere)

        let profile = HelperConfinement.standard(home: home).profile(forExecutable: cat, arguments: [], home: home)

        let literal = HelperPaths.canonical(home.appending(path: "Downloads", directoryHint: .isDirectory).path)
        let physical = HelperPaths.resolved(elsewhere.path)
        #expect(profile?.contains(rules(literal)) == true)
        #expect(profile?.contains(rules(physical)) == true)
    }

    @Test func aLinkNamedInAnotherCaseAsAProtectedFolderExemptsNothing() throws {
        // The default file system ignores case, so ~/downloads is the same folder as ~/Downloads and exempts nothing.
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let home = try scratch.folder("home")
        let elsewhere = try scratch.folder("elsewhere/Downloads")
        try scratch.link("home/downloads", to: elsewhere)
        let downloads = home.appending(path: "Downloads", directoryHint: .isDirectory)

        let profile = HelperConfinement(protectedDirectories: [downloads]).profile(forExecutable: cat, arguments: [], home: home)

        #expect(profile == header + rules(HelperPaths.canonical(downloads.path)))
    }

    @Test func aCommandThatNeedsEveryProtectedFolderGivesNoProfile() throws {
        let scratch = try HelperTestScratch()
        defer { scratch.remove() }
        let documents = scratch.root.appending(path: "Documents", directoryHint: .isDirectory)
        let tool = try scratch.script("Documents/tool", "exit 0")

        let profile = HelperConfinement(protectedDirectories: [documents])
            .profile(forExecutable: tool, arguments: [], home: scratch.root)

        #expect(profile == nil)
    }
}
