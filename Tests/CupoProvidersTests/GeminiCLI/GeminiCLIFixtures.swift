import Foundation
import Testing
import CupoCore
import CupoTestSupport

/// Sanitized Gemini CLI responses from `docs/fixtures`, embedded verbatim, and helpers that build the fake machine
/// they describe. Every secret here is an obviously fake value.
enum GeminiCLIFixtures {
    static let accessToken = "FAKE-GOOGLE-ACCESS-TOKEN"
    static let refreshToken = "FAKE-GOOGLE-REFRESH-TOKEN"
    static let renewedAccessToken = "FAKE-REFRESHED-GOOGLE-ACCESS-TOKEN"
    static let idToken = "FAKE-ID-TOKEN"
    static let clientID = "FAKE-OAUTH-CLIENT-ID.apps.googleusercontent.com"
    static let clientSecret = "FAKE-OAUTH-CLIENT-SECRET"
    static let project = "example-project-123456"
    static let accountEmail = "fake.user@example.com"

    /// `docs/fixtures/gemini-oauth-creds.json`. Its `expiry_date` is months before `TestEnvironment.referenceNow`.
    static let oauthCreds = #"{"access_token":"FAKE-GOOGLE-ACCESS-TOKEN","scope":"https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/userinfo.email openid https://www.googleapis.com/auth/userinfo.profile","token_type":"Bearer","id_token":"FAKE-ID-TOKEN","expiry_date":1783720355616,"refresh_token":"FAKE-GOOGLE-REFRESH-TOKEN"}"#

    /// `docs/fixtures/gemini-token-refresh.json`.
    static let tokenRefresh = #"{"access_token":"FAKE-REFRESHED-GOOGLE-ACCESS-TOKEN","expires_in":3599,"scope":"https://www.googleapis.com/auth/cloud-platform openid","token_type":"Bearer","id_token":"FAKE-ID-TOKEN"}"#

    /// `docs/fixtures/gemini-load-code-assist.json`.
    static let loadCodeAssist = #"{"currentTier":{"id":"free-tier","name":"Gemini Code Assist for individuals","description":"Gemini-powered code suggestions and chat in multiple IDEs"},"allowedTiers":[{"id":"free-tier","name":"Gemini Code Assist for individuals","isDefault":true},{"id":"standard-tier","name":"Gemini Code Assist","userDefinedCloudaicompanionProject":true,"usesGcpTos":true}],"cloudaicompanionProject":"example-project-123456","gcpManaged":false,"paidTier":{"id":"g1-pro-tier","name":"Google AI Pro","description":"Google AI Pro"}}"#

    /// `docs/fixtures/gemini-load-code-assist-no-tier.json`.
    static let loadCodeAssistNoTier = #"{"allowedTiers":[{"id":"standard-tier","name":"Gemini Code Assist","description":"Unlimited coding assistant with the most powerful Gemini models","userDefinedCloudaicompanionProject":true,"usesGcpTos":true}],"gcpManaged":false,"upgradeSubscriptionUri":"https://codeassist.google.com/upgrade"}"#

    /// `docs/fixtures/gemini-retrieve-user-quota.json`.
    static let retrieveUserQuota = #"{"buckets":[{"remainingAmount":"930","remainingFraction":0.93,"resetTime":"2026-10-12T07:00:00Z","tokenType":"REQUESTS","modelId":"gemini-2.5-pro"},{"remainingAmount":"1500","remainingFraction":1,"resetTime":"2026-10-12T07:00:00Z","tokenType":"REQUESTS","modelId":"gemini-2.5-flash"},{"remainingFraction":0.4,"resetTime":"2026-10-12T07:00:00Z","tokenType":"REQUESTS","modelId":"gemini-3-pro-preview"},{"resetTime":"2026-10-12T07:00:00Z","tokenType":"REQUESTS","modelId":"gemini-2.5-flash-lite"}]}"#

    /// `docs/fixtures/gemini-403-no-license.json`.
    static let noLicense = #"{"error":{"code":403,"message":"You do not have a valid license of this product. Please contact your administrator to request a license. If you are not an enterprise user and believe you are receiving this message as an error, please try using the latest version and logging in again. (#3501)","status":"PERMISSION_DENIED","details":[{"@type":"type.googleapis.com/google.rpc.ErrorInfo","reason":"SUBSCRIPTION_REQUIRED","domain":"cloudaicompanion.googleapis.com","metadata":{"uiMessage":"true","error_number":"1001"}}]}}"#

    /// The fixture credentials with `expiry_date` set to `milliseconds`.
    static func oauthCredsExpiring(atMilliseconds milliseconds: Int) -> String {
        oauthCreds.replacingOccurrences(of: "1783720355616", with: String(milliseconds))
    }

    /// Unix milliseconds of an instant, as the CLI writes `expiry_date`.
    static func milliseconds(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 * 1000).rounded())
    }

    /// `~/.gemini`, the CLI’s default home.
    static let geminiHome = TestEnvironment.home.appendingPathComponent(".gemini", isDirectory: true)
    /// The `gemini` launcher, a symbolic link into the installed package.
    static let launcher = URL(fileURLWithPath: "/opt/homebrew/bin/gemini")
    /// The script the launcher resolves to. It is a direct child of the directory that holds the OAuth client.
    static let installedScript = URL(fileURLWithPath: "/opt/homebrew/lib/node_modules/@google/gemini-cli/dist/index.js")
    /// The bundled core package that holds the OAuth client when no script next to the launcher names it.
    static let fallbackScript = URL(fileURLWithPath:
        "/opt/homebrew/lib/node_modules/@google/gemini-cli/node_modules/@google/gemini-cli-core/dist/src/code_assist/oauth2.js")

    /// A script that names the OAuth client with the markers the CLI writes.
    static func clientScript(id: String = clientID, secret: String = clientSecret) -> String {
        """
        const OAUTH_CLIENT_ID = "\(id)";
        const OAUTH_CLIENT_SECRET = "\(secret)";
        """
    }

    /// Writes `oauth_creds.json` into `home`.
    static func installSignIn(in parts: TestParts, contents: String = oauthCreds, home: URL = geminiHome) {
        parts.files.setFile(home.appendingPathComponent("oauth_creds.json"), contents)
    }

    /// Installs the CLI: `/opt/homebrew/bin/gemini` links to the installed script, and the tool is locatable.
    static func installCLI(in parts: TestParts, script: String = clientScript()) {
        parts.files.setSymlink(launcher, to: installedScript)
        parts.files.setFile(installedScript, script)
        parts.processes.setTool("gemini", at: launcher)
    }

    /// Routes the three Google endpoints to the fixtures. Pass a different body to change one answer.
    static func routeAPI(
        in parts: TestParts,
        token: (status: Int, json: String) = (200, GeminiCLIFixtures.tokenRefresh),
        load: (status: Int, json: String) = (200, GeminiCLIFixtures.loadCodeAssist),
        quota: (status: Int, json: String) = (200, GeminiCLIFixtures.retrieveUserQuota)
    ) {
        parts.http.on("POST", urlContaining: "oauth2.googleapis.com/token", status: token.status, json: token.json)
        parts.http.on("POST", urlContaining: "v1internal:loadCodeAssist", status: load.status, json: load.json)
        parts.http.on("POST", urlContaining: "v1internal:retrieveUserQuota", status: quota.status, json: quota.json)
    }

    /// An account with the given Data Source overrides.
    static func account(settings: [String: String] = [:]) -> AgentAccount {
        AgentAccount(name: "Gemini", provider: .geminiCLI, settings: settings)
    }

    /// The error `fetch` throws, or `nil` after recording any other outcome.
    static func providerFailure(_ fetch: () async throws -> ProviderReading) async -> ProviderError? {
        do {
            _ = try await fetch()
            Issue.record("fetchUsage returned a reading where an error was expected.")
            return nil
        } catch let error as ProviderError {
            return error
        } catch {
            Issue.record("fetchUsage threw something other than ProviderError: \(error)")
            return nil
        }
    }
}
