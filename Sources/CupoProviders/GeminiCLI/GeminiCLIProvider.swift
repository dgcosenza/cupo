import Foundation
import CupoCore

/// Reads the per-model quota of the Gemini CLI, renewing an expired session in memory and never writing it back.
public struct GeminiCLIProvider: UsageProvider {
    public let kind: ProviderKind = .geminiCLI

    /// Creates the provider. It holds no state.
    public init() {}

    /// Found when `~/.gemini/oauth_creds.json` exists. Makes no request and launches nothing.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        guard environment.files.fileExists(at: environment.home(".gemini", "oauth_creds.json")) else {
            return .notFound(GeminiCLIMessage.notSignedIn)
        }
        return .found(GeminiCLIMessage.detected)
    }

    /// Fetches the per-model quota: the plan and the project first, then the quota buckets of that project.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let now = environment.now()
        let home = environment.expandingTilde(account.setting(ProviderSettingKey.homePath) ?? "~/.gemini")
        if GeminiCLISession.usesOtherSignIn(home: home, files: environment.files) {
            throw ProviderError.unavailable(GeminiCLIMessage.otherSignIn)
        }

        let credentials = try GeminiCLISession.readCredentials(home: home, files: environment.files)
        let refreshToken = GeminiCLISession.nonBlankUntrimmed(credentials["refresh_token"].stringValue)
        let cliPath = account.setting(ProviderSettingKey.cliPath)

        // The stored access token is used while it is valid. Otherwise the session is renewed in memory, at most once.
        var renewed = false
        var accessToken: String
        if let stored = GeminiCLISession.nonBlankUntrimmed(credentials["access_token"].stringValue),
           !GeminiCLISession.isExpired(GeminiCLISession.expiryDate(in: credentials), now: now) {
            accessToken = stored
        } else {
            accessToken = try await GeminiCLIRenewal.renewedAccessToken(
                refreshToken: refreshToken, cliPath: cliPath, environment: environment)
            renewed = true
        }

        // A 401 renews the token and retries, but only once per fetch: a second 401 means Google rejected the sign-in.
        func call(_ method: String, body: Data) async throws -> JSONValue {
            var response = try await GeminiCLIRequests.post(
                method, body: body, accessToken: accessToken, environment: environment)
            if response.status == 401, !renewed {
                accessToken = try await GeminiCLIRenewal.renewedAccessToken(
                    refreshToken: refreshToken, cliPath: cliPath, environment: environment)
                renewed = true
                response = try await GeminiCLIRequests.post(
                    method, body: body, accessToken: accessToken, environment: environment)
            }
            return try GeminiCLIRequests.payload(of: response, now: environment.now())
        }

        let load = try await call("loadCodeAssist", body: GeminiCLIRequests.loadCodeAssistBody)
        let (planName, project) = try GeminiCLIUsageMapper.account(fromLoad: load)
        guard let quotaBody = GeminiCLIRequests.quotaBody(project: project) else {
            throw ProviderError.invalidResponse(GeminiCLIMessage.unreadable)
        }
        let quota = try await call("retrieveUserQuota", body: quotaBody)
        let windows = GeminiCLIUsageMapper.windows(fromQuota: quota, now: now)
        guard !windows.isEmpty else {
            throw ProviderError.unavailable(GeminiCLIMessage.noQuota)
        }
        return ProviderReading(
            windows: windows,
            planName: planName,
            accountLabel: GeminiCLISession.accountLabel(home: home, files: environment.files),
            facts: [],
            source: .liveAPI
        )
    }
}
