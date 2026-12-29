import Foundation
import CupoCore

/// Finds the OpenRouter key that OpenCode is run with. The sources are read in order, and the first one that holds a key is used.
enum OpenCodeKeySource {
    /// The name of the key in an env-style file.
    static let envName = "OPENROUTER_API_KEY"
    /// The largest env-style file that is read as a keys file. A keys file holds a few lines, so a larger one is not one.
    static let maximumKeysFileBytes = 1 << 20

    /// The saved key, or `nil` when no source holds one. The sources, in order, are the account's `keysFilePath` setting,
    /// `~/.config/opencode/keys.env` and `~/.local/share/opencode/auth.json`. A source that is missing, cannot be read or
    /// holds no key is passed over, so a keys file without the key does not hide the key that a later source holds.
    static func openRouterKey(for account: AgentAccount, in environment: ProviderEnvironment) -> String? {
        var keysFiles: [URL] = []
        if let override = account.setting(ProviderSettingKey.keysFilePath) {
            keysFiles.append(environment.expandingTilde(override))
        }
        keysFiles.append(OpenCodePaths.defaultKeysFile(in: environment))
        for file in keysFiles {
            if let key = envFileKey(at: file, in: environment) {
                return key
            }
        }
        return authFileKey(at: OpenCodePaths.authFile(in: environment), in: environment)
    }

    /// The key that an env-style text assigns to `OPENROUTER_API_KEY`, or `nil`. Lines are `NAME=value`, with an optional
    /// `export` before the name, an optional pair of quotes around the value and `#` comments. The last assignment wins,
    /// as it does when a shell reads the file, so an empty last assignment leaves no key.
    static func openRouterKey(inEnvText text: String) -> String? {
        var key: String?
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), let parsed = parseAssignment(trimmed) else { continue }
            guard parsed.name == envName else { continue }
            key = parseValue(parsed.raw)
        }
        return key
    }

    /// The `openrouter.key` of OpenCode's auth file, when its type is `api`. `nil` for any other content.
    static func openRouterKey(inAuthData data: Data) -> String? {
        guard let root = try? JSONValue.parse(data) else { return nil }
        let entry = root["openrouter"]
        guard entry["type"].stringValue == "api" else { return nil }
        return entry["key"].nonBlankText
    }

    /// The key of one env-style file. A file that is missing, a folder, or a file that cannot be read holds no key, and neither
    /// does a file larger than `maximumKeysFileBytes`. Reading stops one byte past the limit, so a path that names something
    /// large cannot fill memory at every refresh, and a key is never read short at the limit.
    private static func envFileKey(at file: URL, in environment: ProviderEnvironment) -> String? {
        guard let data = try? environment.files.read(from: file, offset: 0, maxLength: maximumKeysFileBytes + 1),
              data.count <= maximumKeysFileBytes else {
            return nil
        }
        return openRouterKey(inEnvText: String(decoding: data, as: UTF8.self))
    }

    /// The key of OpenCode's auth file. A file that is missing, unreadable, or larger than `maximumKeysFileBytes` holds no key.
    private static func authFileKey(at file: URL, in environment: ProviderEnvironment) -> String? {
        guard let data = try? environment.files.read(from: file, offset: 0, maxLength: maximumKeysFileBytes + 1),
              data.count <= maximumKeysFileBytes else {
            return nil
        }
        return openRouterKey(inAuthData: data)
    }

    /// The name and the raw value of an assignment line, without a leading `export`. `nil` when the line has no `=`.
    private static func parseAssignment(_ line: String) -> (name: String, raw: String)? {
        var body = Substring(line)
        if body.hasPrefix("export") {
            let afterWord = body.dropFirst("export".count)
            if afterWord.first?.isWhitespace == true {
                body = afterWord.drop(while: { $0.isWhitespace })
            }
        }
        guard let equals = body.firstIndex(of: "=") else { return nil }
        let name = body[..<equals].trimmingCharacters(in: .whitespaces)
        let raw = String(body[body.index(after: equals)...])
        return (name, raw)
    }

    /// The key in a raw value. A quoted value ends at its closing quote, and an unquoted one ends at a ` #` comment.
    /// `nil` when nothing is left.
    private static func parseValue(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let value: String
        if let quote = trimmed.first, quote == "\"" || quote == "'" {
            value = String(trimmed.dropFirst().prefix(while: { $0 != quote }))
        } else {
            value = withoutComment(trimmed)
        }
        let key = value.trimmingCharacters(in: .whitespaces)
        return key.isEmpty ? nil : key
    }

    /// The text before a comment. A `#` starts a comment when it begins the text or follows white space.
    private static func withoutComment(_ text: String) -> String {
        var previous: Character?
        for index in text.indices {
            let character = text[index]
            if character == "#", previous?.isWhitespace ?? true {
                return String(text[..<index])
            }
            previous = character
        }
        return text
    }
}
