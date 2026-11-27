import Foundation
import CupoCore

/// Finds the Claude Code sign-in in the order of docs/PROVIDERS.md (P1): the account’s credentials file, then the
/// keychain item, then `~/.claude/.credentials.json` when the keychain has no item. Read only.
enum ClaudeCodeCredentialStore {
    /// The keychain service the Claude Code CLI stores its sign-in under.
    static let defaultService = "Claude Code-credentials"

    /// Reads the sign-in this account points at. Throws `ProviderError` only.
    static func load(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ClaudeCodeSignIn {
        if let path = account.setting(ProviderSettingKey.credentialsPath) {
            // An explicit file is the only source for this account, so a missing file never falls back to the keychain.
            return try parseFile(at: environment.expandingTilde(path), in: environment)
        }
        let service = account.setting(ProviderSettingKey.keychainService) ?? defaultService
        if let secret = try await environment.keychain.genericPassword(service: service, account: nil) {
            return try ClaudeCodeCredentials.parse(secret)
        }
        return try parseFile(at: defaultFile(in: environment), in: environment)
    }

    /// Offline check: a keychain item or the default credentials file exists. A keychain error counts as not found.
    /// The keychain is asked only whether the item exists, so the sign-in’s tokens are not read for this answer.
    static func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        if await keychainHoldsItem(in: environment) {
            return .found(String(localized: "Signed in — credentials found in the keychain."))
        }
        if environment.files.fileExists(at: defaultFile(in: environment)) {
            return .found(String(localized: "Signed in — credentials found in ~/.claude."))
        }
        return .notFound(ClaudeCodeFailure.notSignedIn.message)
    }

    /// Whether the default keychain item exists. A keychain that cannot answer without its secret falls back to reading
    /// it, which only happens for a conformer that predates the existence check.
    private static func keychainHoldsItem(in environment: ProviderEnvironment) async -> Bool {
        if let presence = environment.keychain as? any KeychainPresenceChecking {
            return (try? await presence.hasGenericPassword(service: defaultService, account: nil)) ?? false
        }
        return (try? await environment.keychain.genericPassword(service: defaultService, account: nil)) != nil
    }

    /// `~/.claude/.credentials.json` under the user’s home directory.
    static func defaultFile(in environment: ProviderEnvironment) -> URL {
        environment.home(".claude", ".credentials.json")
    }

    /// A missing file means not signed in. A file that exists but cannot be read holds no usable token, so it is signed out.
    private static func parseFile(at url: URL, in environment: ProviderEnvironment) throws -> ClaudeCodeSignIn {
        guard environment.files.fileExists(at: url) else {
            throw ClaudeCodeFailure.notSignedIn
        }
        let data = (try? environment.files.contents(of: url)) ?? Data()
        return try ClaudeCodeCredentials.parse(data)
    }
}
