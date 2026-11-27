import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore

/// `TemplateDetector` finds a template by existence checks only (E4.1): an application bundle, a command or a settings folder,
/// in that order, and it never opens, reads or runs anything.
@Suite struct TemplateDetectorTests {
    /// An environment over fakes, with the home folder `/Users/tester`.
    private func environment(files: InMemoryFileAccess, processes: FakeProcessRunner) -> ProviderEnvironment {
        ProviderEnvironment(http: FakeHTTPClient(), files: files, keychain: FakeKeychain(), processes: processes,
                            homeDirectory: TestEnvironment.home, now: { TestEnvironment.referenceNow })
    }

    @Test func anApplicationInTheApplicationsFolderIsFound() {
        let files = InMemoryFileAccess()
        files.setFile(URL(fileURLWithPath: "/Applications/Cursor.app/Contents/Info.plist"), "")

        let result = TemplateDetector.detect(AgentTemplateCatalog.cursor, in: environment(files: files, processes: FakeProcessRunner()))

        #expect(result == .found("Cursor is installed."))
    }

    @Test func anApplicationInTheUsersApplicationsFolderIsFound() {
        let files = InMemoryFileAccess()
        files.setFile(URL(fileURLWithPath: "/Users/tester/Applications/Cursor.app/Contents/Info.plist"), "")

        let result = TemplateDetector.detect(AgentTemplateCatalog.cursor, in: environment(files: files, processes: FakeProcessRunner()))

        #expect(result == .found("Cursor is installed."))
    }

    @Test func aCommandOnTheToolSearchPathIsFoundAndNamedInTheSentence() {
        let processes = FakeProcessRunner()
        processes.setTool("qwen", at: URL(fileURLWithPath: "/usr/local/bin/qwen"))

        let result = TemplateDetector.detect(AgentTemplateCatalog.qwenCode,
                                             in: environment(files: InMemoryFileAccess(), processes: processes))

        #expect(result == .found("The `qwen` command is installed."))
    }

    @Test func aSettingsFolderInTheHomeFolderIsFound() {
        let files = InMemoryFileAccess()
        files.setFile(URL(fileURLWithPath: "/Users/tester/.codeium/windsurf/settings.json"), "{}")

        let result = TemplateDetector.detect(AgentTemplateCatalog.windsurf, in: environment(files: files, processes: FakeProcessRunner()))

        #expect(result == .found("Its settings folder is present."))
    }

    @Test func anApplicationIsNamedBeforeACommandOrASettingsFolder() {
        let files = InMemoryFileAccess()
        files.setFile(URL(fileURLWithPath: "/Applications/Kiro.app/Contents/Info.plist"), "")
        files.setFile(URL(fileURLWithPath: "/Users/tester/.kiro/settings.json"), "{}")
        let processes = FakeProcessRunner()
        processes.setTool("kiro-cli", at: URL(fileURLWithPath: "/usr/local/bin/kiro-cli"))

        let result = TemplateDetector.detect(AgentTemplateCatalog.kiro, in: environment(files: files, processes: processes))

        #expect(result == .found("Kiro is installed."))
    }

    @Test func aTemplateWithNothingOnThisMacIsNotFound() {
        let result = TemplateDetector.detect(AgentTemplateCatalog.perplexity,
                                             in: environment(files: InMemoryFileAccess(), processes: FakeProcessRunner()))

        #expect(!result.isDetected)
        #expect(result.summary == "Perplexity was not found on this Mac.")
    }

    @Test func aFileThatOnlyStartsWithTheNameOfAnApplicationIsNotTheApplication() {
        let files = InMemoryFileAccess()
        files.setFile(URL(fileURLWithPath: "/Applications/Cursor.app.old"), "")

        let result = TemplateDetector.detect(AgentTemplateCatalog.cursor, in: environment(files: files, processes: FakeProcessRunner()))

        #expect(!result.isDetected)
    }

    @Test func detectionRunsNothingAndOpensNothing() {
        // Only the command lookup is allowed, and it never starts the tool: the fake records every run, so the list stays empty.
        let processes = FakeProcessRunner()
        processes.setTool("qwen", at: URL(fileURLWithPath: "/usr/local/bin/qwen"))
        processes.onRun(tool: "qwen") { _, _ in ProcessOutput(exitCode: 0) }

        _ = TemplateDetector.detect(AgentTemplateCatalog.qwenCode, in: environment(files: InMemoryFileAccess(), processes: processes))

        #expect(processes.invocations.isEmpty)
    }
}
