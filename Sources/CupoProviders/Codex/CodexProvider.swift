import Foundation
import CupoCore

/// Codex usage windows, read from the ChatGPT usage endpoint.
///
/// The session comes from `~/.codex/auth.json` (or the `homePath` override). Cupo never refreshes that session:
/// when the endpoint rejects it, the official CLI is asked for the same numbers and renews its own session.
public struct CodexProvider: UsageProvider {
    public let kind: ProviderKind = .codex

    /// Creates the provider. It holds no state, so one instance serves every account.
    public init() {}

    /// Found when `~/.codex/auth.json` exists. Offline: it reads no contents, makes no request and starts no process.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        guard environment.files.fileExists(at: environment.home(".codex", "auth.json")) else {
            return .notFound(CodexMessage.notSignedIn)
        }
        return .found(CodexMessage.detected)
    }

    /// Reads the account’s Codex usage. Throws `ProviderError` for every failure; cancellation is passed through unchanged.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        do {
            return try await read(account: account, in: environment)
        } catch let error as ProviderError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // The transport and process layers promise to throw only ProviderError (or cancellation). This keeps the
            // promise if one of them breaks it, so the engine never sees an error this provider did not classify.
            throw ProviderError.invalidResponse(CodexMessage.unreadable)
        }
    }

    /// The folder of one Codex profile, which holds `auth.json` and the session logs: the account’s `homePath`, or `~/.codex`.
    static func home(for account: AgentAccount, in environment: ProviderEnvironment) -> URL {
        environment.expandingTilde(account.setting(ProviderSettingKey.homePath) ?? "~/.codex")
    }

    private func read(account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let home = Self.home(for: account, in: environment)
        switch try CodexSignIn.load(from: home, files: environment.files) {
        case .apiKeyOnly:
            throw ProviderError.unavailable(CodexMessage.apiKeyOnly)
        case .signedOut:
            throw ProviderError.needsAuthentication(CodexMessage.signedOut)
        case .chatGPT(let accessToken, let accountID):
            let request = Self.usageRequest(accessToken: accessToken, accountID: accountID, userAgent: environment.userAgent)
            let response = try await environment.http.send(request)
            return try await Self.reading(for: response, account: account, in: environment)
        }
    }

    /// `GET https://chatgpt.com/backend-api/wham/usage`, with the bearer token and, when the file has one, the account identifier.
    static func usageRequest(accessToken: String, accountID: String?, userAgent: String) -> HTTPRequest {
        var headers = [
            "Authorization": "Bearer \(accessToken)",
            "Accept": "application/json",
            "User-Agent": userAgent,
        ]
        if let accountID {
            headers["chatgpt-account-id"] = accountID
        }
        return HTTPRequest(method: "GET", url: usageEndpoint, headers: headers)
    }

    /// A constant literal, so the force unwrap cannot fail.
    private static let usageEndpoint = URL(string: "https://chatgpt.com/backend-api/wham/usage")!

    /// Maps the status of the usage response. A rejected session (401, 403) goes to the CLI bridge, the only renewal Cupo allows.
    private static func reading(
        for response: HTTPResponse,
        account: AgentAccount,
        in environment: ProviderEnvironment
    ) async throws -> ProviderReading {
        switch response.status {
        case 200:
            return try CodexUsageMapper.reading(fromUsageBody: response.body, now: environment.now())
        case 401, 403:
            return try await CodexCLIBridge.reading(for: account, in: environment)
        case 429, 503:
            if let retryAfter = response.retryAfter(relativeTo: environment.now()) {
                throw ProviderError.rateLimited(retryAfter: retryAfter)
            }
            if response.status == 429 {
                throw ProviderError.rateLimited(retryAfter: nil)
            }
            throw ProviderError.network(CodexMessage.temporarilyUnavailable)
        case 500...599:
            throw ProviderError.network(CodexMessage.temporarilyUnavailable)
        default:
            throw ProviderError.invalidResponse(CodexMessage.unexpectedStatus(response.status))
        }
    }
}
