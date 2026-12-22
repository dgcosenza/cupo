import Foundation
import Testing
@testable import CupoUI

@Suite struct AIRewireCommandTests {
    private let home = URL(fileURLWithPath: "/Users/tester")

    @Test func runUsesTheFixedBinaryArguments() {
        let arguments = AIRewireCommand.run.arguments(home: home)
        #expect(arguments == [
            "--home", "/Users/tester",
            "--brain", "/Users/tester/AI-Brain",
            "run",
        ])
    }

    @Test func profileOperatingMemoryAndSkillsKeepOneArgumentEach() {
        let file = URL(fileURLWithPath: "/tmp/note.md")
        #expect(AIRewireCommand.profile(file).arguments(home: home)?.suffix(3).map { $0 } == ["profile", "--file", "/tmp/note.md"])
        #expect(AIRewireCommand.operatingMemory(file).arguments(home: home)?.suffix(3).map { $0 } == ["operating-memory", "--file", "/tmp/note.md"])
        #expect(AIRewireCommand.addSkill(file).arguments(home: home)?.suffix(4).map { $0 } == ["skill", "add", "--file", "/tmp/note.md"])
        #expect(AIRewireCommand.replaceSkill(file).arguments(home: home)?.suffix(4).map { $0 } == ["skill", "replace", "--file", "/tmp/note.md"])
        #expect(AIRewireCommand.removeSkill("weekly-review").arguments(home: home)?.suffix(3).map { $0 } == ["skill", "remove", "weekly-review"])
        #expect(AIRewireCommand.lockSkill("weekly-review").arguments(home: home)?.suffix(3).map { $0 } == ["skill", "lock", "weekly-review"])
        #expect(AIRewireCommand.unlockSkill("weekly-review").arguments(home: home)?.suffix(3).map { $0 } == ["skill", "unlock", "weekly-review"])
    }

    @Test func aSkillNameThatIsNotASingleTokenIsRefused() {
        #expect(AIRewireCommand.removeSkill("Weekly Review").arguments(home: home) == nil)
        #expect(AIRewireCommand.removeSkill("../profile").arguments(home: home) == nil)
        #expect(AIRewireCommand.removeSkill("-leading").arguments(home: home) == nil)
        #expect(AIRewireCommand.removeSkill("double--hyphen").arguments(home: home) == nil)
        #expect(AIRewireCommand.lockSkill("../escape").arguments(home: home) == nil)
        #expect(AIRewireCommand.unlockSkill("Bad Name").arguments(home: home) == nil)
        #expect(AIRewireCommand.isSkillName("weekly-review"))
    }

    @Test func theChildEnvironmentCarriesNoOtherVariables() {
        let environment = AIRewireCommand.childEnvironment(home: home)
        #expect(environment == [
            "HOME": "/Users/tester",
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8",
        ])
    }

    @Test func loadReadsTheSharedFilesAndSkipsASkillWithoutMarkdown() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupo-ai-rewire-\(UUID().uuidString)", isDirectory: true)
        let home = root.appendingPathComponent("home", isDirectory: true)
        let shared = home.appendingPathComponent("AI-Brain/shared", isDirectory: true)
        try FileManager.default.createDirectory(at: shared.appendingPathComponent("skills/alpha"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: shared.appendingPathComponent("skills/not-a-skill"), withIntermediateDirectories: true)
        try Data("PROFILE-TEXT\n".utf8).write(to: shared.appendingPathComponent("profile.md"))
        try Data("MEMORY-TEXT\n".utf8).write(to: shared.appendingPathComponent("operating-memory.md"))
        try Data("# Alpha\n".utf8).write(to: shared.appendingPathComponent("skills/alpha/SKILL.md"))
        try Data("locked\n".utf8).write(to: shared.appendingPathComponent("skills/alpha/LOCKED"))
        try Data(#"{"profile_cap_bytes":1500,"operating_memory_cap_bytes":2400}"#.utf8)
            .write(to: home.appendingPathComponent("AI-Brain/config.json"))
        defer { try? FileManager.default.removeItem(at: root) }

        let draft = AIRewireFiles.load(home: home)
        #expect(draft.profile == "PROFILE-TEXT\n")
        #expect(draft.operatingMemory == "MEMORY-TEXT\n")
        #expect(draft.skills == ["alpha"])
        #expect(draft.lockedSkills == ["alpha"])
        #expect(draft.profileCapBytes == 1500)
        #expect(draft.operatingMemoryCapBytes == 2400)
    }

    @Test func outputProbeMatchesPhrasesAcrossChunkBoundariesAndCase() {
        let probe = AIRewireOutputProbe()
        probe.append(Data("Error: skill 'alpha' Is ".utf8))
        probe.append(Data("Locked\n".utf8))
        probe.append(Data("REJECTED BY SEC".utf8))
        probe.append(Data("URITY GUARD\n".utf8))
        probe.append(Data("Another AI-Rewire ".utf8))
        probe.append(Data("Run Is Active\n".utf8))
        probe.append(Data("Already ".utf8))
        probe.append(Data("Exists\n".utf8))
        #expect(probe.foundSkillLocked)
        #expect(probe.foundSecurityRejected)
        #expect(probe.foundActiveRun)
        #expect(probe.foundAlreadyExists)
    }

    @Test func paceCountdownHandlesExtremeFutureDatesWithoutTrapping() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let huge = Date(timeIntervalSince1970: 1e20)
        let text = NotificationText.paceCountdown(from: now, to: huge)
        #expect(!text.isEmpty)
    }

    @Test func sessionCountParsesBrainFooterLine() {
        let brain = """
        # Shared brain
        ---
        The store holds 22056 sessions from 5 AIs and 173 memory files. Commands: `ai-rewire status`.
        """
        #expect(AIRewireFiles.sessionCount(inBrainMarkdown: brain) == 22_056)
        #expect(AIRewireFiles.sessionCount(inBrainMarkdown: "No footer here") == nil)
    }

    @Test func toolbarButtonPresentationReflectsEveryActionState() {
        let now = Date(timeIntervalSince1970: 1_797_969_318)

        let idle = AIRewireButtonPresentation.make(state: .idle, isAvailable: true, isDemo: false)
        #expect(!idle.isDisabled)
        #expect(!idle.isSpinning)
        #expect(idle.symbolName == "brain")
        #expect(idle.tone == .neutral)
        #expect(idle.footerStatus == nil)

        let demo = AIRewireButtonPresentation.make(state: .idle, isAvailable: true, isDemo: true)
        #expect(demo.isDisabled)

        let missing = AIRewireButtonPresentation.make(state: .idle, isAvailable: false, isDemo: false)
        #expect(missing.isDisabled)

        let running = AIRewireButtonPresentation.make(state: .running, isAvailable: true, isDemo: false)
        #expect(running.isDisabled)
        #expect(running.isSpinning)
        #expect(running.tone == .active)
        #expect(running.footerStatus != nil)

        let completed = AIRewireButtonPresentation.make(
            state: .completed(now), isAvailable: true, isDemo: false, sessionCount: 22_056
        )
        #expect(!completed.isDisabled)
        #expect(!completed.isSpinning)
        #expect(completed.symbolName == "checkmark.circle.fill")
        #expect(completed.tone == .success)
        #expect(completed.helpText.contains("22") && completed.helpText.contains("sessions"))
        #expect(completed.footerStatus != nil)

        let failed = AIRewireButtonPresentation.make(state: .failed(now, 2), isAvailable: true, isDemo: false)
        #expect(!failed.isDisabled)
        #expect(failed.symbolName == "exclamationmark.triangle.fill")
        #expect(failed.tone == .warning)
        #expect(failed.helpText.contains("2"))

        let active = AIRewireButtonPresentation.make(state: .alreadyRunning, isAvailable: true, isDemo: false)
        #expect(active.tone == .warning)
    }
}
