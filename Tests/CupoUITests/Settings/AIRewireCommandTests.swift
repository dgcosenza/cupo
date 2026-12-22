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
}
