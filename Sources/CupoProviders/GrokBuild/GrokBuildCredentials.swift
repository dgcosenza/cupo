import Foundation
import CupoCore

/// One sign-in entry of `auth.json`. The key is the bearer token, so a session lives in a local variable for one fetch and is never stored.
struct GrokBuildSession: Sendable {
    /// The bearer token for the billing request.
    let key: String
    /// When the sign-in expires, when the file says so.
    let expiresAt: Date?
    /// The account’s e-mail address, shown as the account label.
    let email: String?
}

extension GrokBuildSession: CustomStringConvertible, CustomDebugStringConvertible {
    /// Hides the key, so printing or dumping a session cannot leak it.
    var description: String { "GrokBuildSession(key: <redacted>)" }

    var debugDescription: String { description }
}

/// Finds the Grok home and selects the sign-in entry that Cupo uses from `auth.json`.
enum GrokBuildCredentials {
    /// The Grok home when the account has no `homePath` override.
    static let defaultHome = "~/.grok"
    /// A session that expires within this many seconds counts as expired.
    static let expiryMargin: TimeInterval = 60

    /// The default Grok home, with `~` expanded.
    static func defaultHomeDirectory(in environment: ProviderEnvironment) -> URL {
        environment.expandingTilde(defaultHome)
    }

    /// The account’s Grok home: its `homePath` override with `~` expanded, or else the default home.
    static func homeDirectory(for account: AgentAccount, in environment: ProviderEnvironment) -> URL {
        guard let override = account.setting(ProviderSettingKey.homePath) else {
            return defaultHomeDirectory(in: environment)
        }
        return environment.expandingTilde(override)
    }

    /// Reads `<home>/auth.json` and selects its sign-in entry.
    /// A missing file is `notInstalled`. A file that cannot be read or is not a JSON object is `invalidResponse`, as for every
    /// provider that reads a credential file. An object without a usable entry is `needsAuthentication`.
    static func readSession(home: URL, in environment: ProviderEnvironment) throws -> GrokBuildSession {
        let file = home.appendingPathComponent("auth.json")
        guard environment.files.fileExists(at: file) else {
            throw ProviderError.notInstalled(GrokBuildMessage.notSignedIn)
        }
        guard let session = selectSession(from: try readDocument(at: file, in: environment)) else {
            throw ProviderError.needsAuthentication(GrokBuildMessage.signedOut)
        }
        return session
    }

    /// The parsed file. Throws `invalidResponse` when the file cannot be read or is not a JSON object.
    private static func readDocument(at file: URL, in environment: ProviderEnvironment) throws -> JSONValue {
        let data: Data
        do {
            data = try environment.files.contents(of: file)
        } catch {
            throw ProviderError.invalidResponse(GrokBuildMessage.unreadable)
        }
        guard let root = try? JSONValue.parse(data), root.objectValue != nil else {
            throw ProviderError.invalidResponse(GrokBuildMessage.unreadable)
        }
        return root
    }

    /// The entry with the latest expiry. Entries without a key are ignored, and an entry without an expiry ranks below every dated one.
    /// Ties keep the entry whose name sorts first, so the choice never depends on dictionary order.
    static func selectSession(from root: JSONValue) -> GrokBuildSession? {
        guard let entries = root.objectValue else { return nil }
        var best: GrokBuildSession?
        for (_, entry) in entries.sorted(by: { $0.key < $1.key }) {
            guard let candidate = session(from: entry) else { continue }
            guard let current = best else {
                best = candidate
                continue
            }
            if isLater(candidate.expiresAt, than: current.expiresAt) {
                best = candidate
            }
        }
        return best
    }

    /// `true` when the session expires within `expiryMargin` seconds of `now`. A session without an expiry is not treated as expired, so the service decides.
    static func isExpired(_ session: GrokBuildSession, at now: Date) -> Bool {
        guard let expiresAt = session.expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) <= expiryMargin
    }

    /// The entry as a session. `nil` unless the entry is an object whose `key` is a non-empty string.
    private static func session(from entry: JSONValue) -> GrokBuildSession? {
        guard let key = entry["key"].stringValue, !key.isEmpty else { return nil }
        return GrokBuildSession(
            key: key,
            expiresAt: FlexibleDateParser.date(from: entry["expires_at"]),
            email: nonEmpty(entry["email"].stringValue)
        )
    }

    /// `true` when `candidate` is later than `current`. A dated expiry is later than no expiry.
    private static func isLater(_ candidate: Date?, than current: Date?) -> Bool {
        guard let candidate else { return false }
        guard let current else { return true }
        return candidate > current
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }
}
