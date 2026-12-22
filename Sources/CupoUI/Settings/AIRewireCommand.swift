import Foundation

/// One thing Cupo can ask the local AI-Rewire binary to do. The argument list is fixed: no shell and no extra flags.
enum AIRewireCommand: Equatable {
    case run
    case profile(URL)
    case operatingMemory(URL)
    case addSkill(URL)
    case replaceSkill(URL)
    case removeSkill(String)
    case lockSkill(String)
    case unlockSkill(String)

    /// The argument vector for `~/.local/bin/ai-rewire`, or `nil` when a skill name is not one AI-Rewire accepts.
    func arguments(home: URL) -> [String]? {
        let brain = home.appendingPathComponent("AI-Brain", isDirectory: true).path
        let base = ["--home", home.path, "--brain", brain]
        switch self {
        case .run:
            return base + ["run"]
        case .profile(let file):
            return base + ["profile", "--file", file.path]
        case .operatingMemory(let file):
            return base + ["operating-memory", "--file", file.path]
        case .addSkill(let file):
            return base + ["skill", "add", "--file", file.path]
        case .replaceSkill(let file):
            return base + ["skill", "replace", "--file", file.path]
        case .removeSkill(let name):
            guard Self.isSkillName(name) else { return nil }
            return base + ["skill", "remove", name]
        case .lockSkill(let name):
            guard Self.isSkillName(name) else { return nil }
            return base + ["skill", "lock", name]
        case .unlockSkill(let name):
            guard Self.isSkillName(name) else { return nil }
            return base + ["skill", "unlock", name]
        }
    }

    /// The environment the child is given. Nothing else from Cupo’s environment is passed through.
    static func childEnvironment(home: URL) -> [String: String] {
        [
            "HOME": home.path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8",
        ]
    }

    /// A skill name AI-Rewire stores: lower-case words separated by single hyphens.
    static func isSkillName(_ name: String) -> Bool {
        !name.isEmpty
            && !name.hasPrefix("-")
            && !name.hasSuffix("-")
            && !name.contains("--")
            && name.unicodeScalars.allSatisfy { scalar in
                let value = scalar.value
                return (48...57).contains(value) || (97...122).contains(value) || value == 45
            }
    }
}

/// The shared profile, operating memory and skills AI-Rewire keeps under a home directory.
enum AIRewireFiles {
    static let defaultProfileCapBytes = 1_375
    static let defaultOperatingMemoryCapBytes = 2_200

    struct Draft: Equatable {
        var profile: String
        var operatingMemory: String
        var skills: [String]
        var lockedSkills: Set<String> = []
        var profileCapBytes: Int = AIRewireFiles.defaultProfileCapBytes
        var operatingMemoryCapBytes: Int = AIRewireFiles.defaultOperatingMemoryCapBytes
    }

    private struct PartialConfig: Decodable {
        var profileCapBytes: Int?
        var operatingMemoryCapBytes: Int?

        enum CodingKeys: String, CodingKey {
            case profileCapBytes = "profile_cap_bytes"
            case operatingMemoryCapBytes = "operating_memory_cap_bytes"
        }
    }

    static func brain(home: URL) -> URL {
        home.appendingPathComponent("AI-Brain", isDirectory: true)
    }

    static func load(home: URL, fileManager: FileManager = .default) -> Draft {
        let brainRoot = brain(home: home)
        let root = brainRoot.appendingPathComponent("shared", isDirectory: true)
        let skillsDir = root.appendingPathComponent("skills", isDirectory: true)
        let skills = skillNames(in: skillsDir, fileManager: fileManager)
        let locked = Set(skills.filter { name in
            fileManager.fileExists(atPath: skillsDir.appendingPathComponent(name).appendingPathComponent("LOCKED").path)
        })
        let caps = readCaps(at: brainRoot.appendingPathComponent("config.json"))
        return Draft(
            profile: text(at: root.appendingPathComponent("profile.md"), fileManager: fileManager),
            operatingMemory: text(at: root.appendingPathComponent("operating-memory.md"), fileManager: fileManager),
            skills: skills,
            lockedSkills: locked,
            profileCapBytes: caps.profile,
            operatingMemoryCapBytes: caps.operatingMemory
        )
    }

    private static func readCaps(at configURL: URL) -> (profile: Int, operatingMemory: Int) {
        guard let data = try? Data(contentsOf: configURL),
              let parsed = try? JSONDecoder().decode(PartialConfig.self, from: data) else {
            return (defaultProfileCapBytes, defaultOperatingMemoryCapBytes)
        }
        let profileCap = parsed.profileCapBytes.flatMap { $0 > 0 ? $0 : nil } ?? defaultProfileCapBytes
        let memoryCap = parsed.operatingMemoryCapBytes.flatMap { $0 > 0 ? $0 : nil } ?? defaultOperatingMemoryCapBytes
        return (profileCap, memoryCap)
    }

    private static func text(at url: URL, fileManager: FileManager) -> String {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// Extracts the session count from the footer line of `BRAIN.md` ("The store holds N sessions..."), if present.
    static func sessionCount(inBrainMarkdown text: String) -> Int? {
        guard let marker = text.range(of: "The store holds ") else { return nil }
        let remainder = text[marker.upperBound...]
        let digits = remainder.prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        return Int(digits)
    }

    /// Directory names under `skills` that contain a `SKILL.md` and are names AI-Rewire accepts.
    private static func skillNames(in directory: URL, fileManager: FileManager) -> [String] {
        guard let children = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        return children.compactMap { child in
            let name = child.lastPathComponent
            guard AIRewireCommand.isSkillName(name),
                  fileManager.fileExists(atPath: child.appendingPathComponent("SKILL.md").path) else {
                return nil
            }
            return name
        }.sorted()
    }
}
