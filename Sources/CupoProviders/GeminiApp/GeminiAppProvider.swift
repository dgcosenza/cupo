import Foundation
import os
import CupoCore

private let geminiHTTPLog = Logger(subsystem: "net.fnxlabs.cupo", category: "provider")

/// The chat limits of the Gemini app, read from the Usage page with the Chrome session already on this Mac.
///
/// Cookies are decrypted in memory, sent only to `gemini.google.com`, and never stored or shown. The 5-hour and weekly
/// windows are Gemini’s own chat limits, not Antigravity’s and not Gemini CLI’s.
public struct GeminiAppProvider: UsageProvider {
    public let kind: ProviderKind = .geminiApp

    /// Creates the provider. It holds no state, so one instance serves every account.
    public init() {}

    /// Found when the Gemini app is installed in `/Applications` or in `~/Applications`. Offline: the app is not opened.
    public func detect(in environment: ProviderEnvironment) async -> DetectionResult {
        let copies = [
            URL(fileURLWithPath: "/Applications/Gemini.app"),
            environment.home("Applications", "Gemini.app"),
        ]
        guard copies.contains(where: { environment.files.fileExists(at: $0) }) else {
            return .notFound(String(localized: "The Gemini app was not found on this Mac."))
        }
        return .found(String(localized: "The Gemini app is installed on this Mac."))
    }

    /// The 5-hour and weekly chat windows. Tries each Chrome profile, and within a profile the default Google account
    /// and then `/u/1` through `/u/3`. Hand-entered windows on the account are not used.
    public func fetchUsage(for account: AgentAccount, in environment: ProviderEnvironment) async throws -> ProviderReading {
        let sessions = try await GeminiChromeSession.cookieHeaders(in: environment)
        guard !sessions.isEmpty else {
            throw ProviderError.needsAuthentication(GeminiAppMessages.signedOut)
        }
        for header in sessions {
            if let reading = try await reading(cookieHeader: header, in: environment) {
                return reading
            }
        }
        throw ProviderError.needsAuthentication(GeminiAppMessages.signedOut)
    }

    /// The first account prefix in this Chrome profile that reports windows, or `nil` when the profile is signed out
    /// or every prefix denies the limits. A transport or page failure is thrown rather than tried again.
    private func reading(cookieHeader: String, in environment: ProviderEnvironment) async throws -> ProviderReading? {
        for prefix in GeminiWebUsage.accountPrefixes {
            guard let url = GeminiWebUsage.url(accountPrefix: prefix) else { continue }
            let response = try await environment.http.send(HTTPRequest(
                url: url,
                headers: [
                    "Accept": "application/json, text/plain, */*",
                    "Cookie": cookieHeader,
                    "Referer": "https://gemini.google.com/usage",
                    "User-Agent": environment.userAgent,
                ],
                timeout: 20
            ))
            let outcome = GeminiWebUsage.classify(response, now: environment.now())
            geminiHTTPLog.debug("gemini.http status=\(response.status, privacy: .public) outcome=\(outcome.logLabel, privacy: .public)")
            switch outcome {
            case .reading(let reading):
                return reading
            case .nextAccount:
                continue
            case .signedOut:
                return nil
            case .verification:
                throw ProviderError.network(GeminiAppMessages.verification)
            case .rateLimited(let retryAfter):
                throw ProviderError.rateLimited(retryAfter: retryAfter)
            case .temporarilyUnavailable:
                throw ProviderError.network(GeminiAppMessages.unavailable)
            case .noWindows:
                throw ProviderError.unavailable(GeminiAppMessages.noWindows)
            case .invalid:
                throw ProviderError.invalidResponse(GeminiAppMessages.unreadable)
            }
        }
        // Every prefix denied the limits. Another Chrome profile may be the signed-in one.
        return nil
    }
}
