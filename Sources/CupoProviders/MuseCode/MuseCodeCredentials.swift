import Foundation
import CupoCore

/// One Muse Code credential kept in memory for the duration of a single fetch.
struct MuseCodeCredential: Sendable {
    let token: String
    let accountLabel: String?
    let planHint: String?

    var isDeviceCodeToken: Bool { token.hasPrefix("dca:") }
    var isInferenceAPIKey: Bool { token.hasPrefix("LLM_") }
}

extension MuseCodeCredential: CustomStringConvertible, CustomDebugStringConvertible {
    var description: String { "MuseCodeCredential(token: <redacted>)" }
    var debugDescription: String { description }
}

/// Locates Meta Muse Code configuration files, keychain items, environment variables,
/// CLI executables, and local session directories without ever leaking secrets.
enum MuseCodeCredentials {
    static let defaultKeychainService = "ai.meta.dev.credentials"
    static let credentialFileNames = ["auth.json", "credentials.json", "settings.json"]
    static let environmentTokenKeys = ["MUSE_TOKEN", "META_API_KEY", "MODEL_API_KEY"]

    /// Candidate config directories in strict precedence order.
    /// When `configDir` (or fallback `homePath`) is configured on the account, only that directory is inspected.
    static func configDirectories(for account: AgentAccount?, in environment: ProviderEnvironment) -> [URL] {
        if let override = account?.setting(ProviderSettingKey.configDir) ?? account?.setting(ProviderSettingKey.homePath) {
            return [environment.expandingTilde(override)]
        }
        var dirs: [URL] = []
        var seen = Set<String>()
        func add(_ url: URL) {
            let key = url.standardizedFileURL.path
            if seen.insert(key).inserted {
                dirs.append(url)
            }
        }
        if let xdg = environment.environmentVariable("XDG_CONFIG_HOME") {
            add(environment.expandingTilde(xdg).appendingPathComponent("muse", isDirectory: true))
        }
        add(environment.home(".config", "muse"))
        if let appData = environment.environmentVariable("APPDATA") {
            add(URL(fileURLWithPath: appData, isDirectory: true).appendingPathComponent("muse", isDirectory: true))
        }
        add(environment.home(".muse"))
        return dirs
    }

    /// Candidate local session directories in precedence order.
    static func sessionDirectories(for account: AgentAccount?, in environment: ProviderEnvironment) -> [URL] {
        var dirs: [URL] = []
        var seen = Set<String>()
        func add(_ url: URL) {
            let key = url.standardizedFileURL.path
            if seen.insert(key).inserted {
                dirs.append(url)
            }
        }
        if let override = account?.setting(ProviderSettingKey.configDir) ?? account?.setting(ProviderSettingKey.homePath) {
            add(environment.expandingTilde(override).appendingPathComponent("sessions", isDirectory: true))
        }
        if let xdgData = environment.environmentVariable("XDG_DATA_HOME") {
            add(environment.expandingTilde(xdgData).appendingPathComponent("muse", isDirectory: true)
                .appendingPathComponent("sessions", isDirectory: true))
        }
        add(environment.home(".local", "share", "muse", "sessions"))
        if let localAppData = environment.environmentVariable("LOCALAPPDATA") {
            add(URL(fileURLWithPath: localAppData, isDirectory: true)
                .appendingPathComponent("muse", isDirectory: true)
                .appendingPathComponent("sessions", isDirectory: true))
        }
        return dirs
    }

    /// Locates the `muse` CLI executable via account override, PATH search, or well-known install locations.
    static func locateCLI(for account: AgentAccount?, in environment: ProviderEnvironment) -> URL? {
        if let override = account?.setting(ProviderSettingKey.binaryPath) ?? account?.setting(ProviderSettingKey.cliPath) {
            let url = environment.expandingTilde(override)
            return environment.files.fileExists(at: url) || environment.processes.locate(url.path) != nil ? url : nil
        }
        if let located = environment.processes.locate("muse") {
            return located
        }
        let fallbacks = [
            environment.home(".local", "bin", "muse"),
            URL(fileURLWithPath: "/opt/homebrew/bin/muse"),
            URL(fileURLWithPath: "/usr/local/bin/muse"),
        ]
        for candidate in fallbacks where environment.files.fileExists(at: candidate) {
            return candidate
        }
        return nil
    }

    /// Checks whether any config credential file exists (offline, does not read contents).
    static func hasConfigFile(in environment: ProviderEnvironment) -> Bool {
        for dir in configDirectories(for: nil, in: environment) {
            for name in credentialFileNames {
                if environment.files.fileExists(at: dir.appendingPathComponent(name)) {
                    return true
                }
            }
        }
        return false
    }

    /// Non-interactive presence check for the macOS keychain item `ai.meta.dev.credentials`.
    /// Gracefully returns `false` when missing, locked, or denied.
    static func hasKeychainEntry(in environment: ProviderEnvironment) async -> Bool {
        if let checker = environment.keychain as? any KeychainPresenceChecking {
            return (try? await checker.hasGenericPassword(service: defaultKeychainService, account: nil)) ?? false
        }
        return ((try? await environment.keychain.genericPassword(service: defaultKeychainService, account: nil)) ?? nil) != nil
    }

    /// Checks whether any supported Muse environment variable is set.
    static func hasEnvironmentToken(in environment: ProviderEnvironment) -> Bool {
        environmentTokenKeys.contains { environment.environmentVariable($0) != nil }
    }

    /// Resolves the best available credential in strict precedence order:
    /// 1. Config files (`auth.json`, `credentials.json`, `settings.json`)
    /// 2. Keychain (`ai.meta.dev.credentials`)
    /// 3. Environment variables (`MUSE_TOKEN`, `META_API_KEY`, `MODEL_API_KEY`)
    ///
    /// A `dca:` device-code token always takes precedence over a non-`dca:` key (such as an `LLM_` key)
    /// when both are present across sources, while keeping strict source ordering within each class.
    static func resolveCredential(for account: AgentAccount, in environment: ProviderEnvironment) async -> MuseCodeCredential? {
        var candidates: [MuseCodeCredential] = []

        for dir in configDirectories(for: account, in: environment) {
            for name in credentialFileNames {
                let file = dir.appendingPathComponent(name)
                guard environment.files.fileExists(at: file),
                      let data = try? environment.files.contents(of: file),
                      let parsed = parseCredential(from: data) else {
                    continue
                }
                candidates.append(parsed)
            }
        }

        let service = account.setting(ProviderSettingKey.keychainService) ?? defaultKeychainService
        if let secretData = (try? await environment.keychain.genericPassword(service: service, account: nil)) ?? nil,
           let parsed = parseCredential(from: secretData) {
            candidates.append(parsed)
        }

        for key in environmentTokenKeys {
            if let value = environment.environmentVariable(key) {
                candidates.append(MuseCodeCredential(token: value, accountLabel: nil, planHint: nil))
            }
        }

        if let deviceCode = candidates.first(where: \.isDeviceCodeToken) {
            return deviceCode
        }
        return candidates.first
    }

    /// Extracts a credential from raw UTF-8 text (either a JSON document or a bare token string).
    static func parseCredential(from data: Data) -> MuseCodeCredential? {
        let trimmed = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("{"), let root = try? JSONValue.parse(data) {
            return extractCredential(from: root)
        }
        return MuseCodeCredential(token: trimmed, accountLabel: nil, planHint: nil)
    }

    /// Extracts a credential from a JSON object, inspecting top-level keys first and then common nested sections.
    static func extractCredential(from root: JSONValue) -> MuseCodeCredential? {
        let tokenKeys = [
            "device_code_token", "deviceCodeToken",
            "access_token", "accessToken",
            "auth_token", "authToken",
            "token", "session_token", "sessionToken",
            "api_key", "apiKey", "key",
        ]
        let nestedKeys = ["auth", "credentials", "oauth", "session", "muse", "meta", "default", "account"]

        let accountLabel = findFirstString(in: root, keys: ["email", "user_email", "account_email", "username"], nested: nestedKeys)
        let planHint = findFirstString(in: root, keys: ["tier", "plan", "plan_name", "subscription_tier"], nested: nestedKeys)

        var foundTokens: [String] = []
        collectTokens(in: root, tokenKeys: tokenKeys, nestedKeys: nestedKeys, depth: 0, into: &foundTokens)

        if let dca = foundTokens.first(where: { $0.hasPrefix("dca:") }) {
            return MuseCodeCredential(token: dca, accountLabel: accountLabel, planHint: planHint)
        }
        if let first = foundTokens.first {
            return MuseCodeCredential(token: first, accountLabel: accountLabel, planHint: planHint)
        }
        return nil
    }

    private static func collectTokens(
        in value: JSONValue,
        tokenKeys: [String],
        nestedKeys: [String],
        depth: Int,
        into out: inout [String]
    ) {
        guard depth <= 3, let object = value.objectValue else { return }
        for key in tokenKeys {
            if let text = object[key]?.nonBlankText {
                out.append(text)
            }
        }
        for nested in nestedKeys {
            if let child = object[nested], child.objectValue != nil {
                collectTokens(in: child, tokenKeys: tokenKeys, nestedKeys: nestedKeys, depth: depth + 1, into: &out)
            }
        }
    }

    private static func findFirstString(in value: JSONValue, keys: [String], nested: [String]) -> String? {
        guard let object = value.objectValue else { return nil }
        for key in keys {
            if let text = object[key]?.nonBlankText {
                return text
            }
        }
        for section in nested {
            if let child = object[section]?.objectValue {
                for key in keys {
                    if let text = child[key]?.nonBlankText {
                        return text
                    }
                }
            }
        }
        return nil
    }
}
