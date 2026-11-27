import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The Codex fetch flow over the fakes: the sign-in file, the usage request and the status table.
@Suite struct CodexFetchFlowTests {
    private let provider = CodexProvider()

    @Test func kindIsCodex() {
        #expect(CodexProvider().kind == .codex)
    }

    @Test func chatGPTSessionReadsTheUsageEndpoint() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: CodexFixtures.usage)

        let reading = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)

        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(reading.planName == "Plus")
        #expect(reading.accountLabel == "person@example.com")
        #expect(reading.source == .liveAPI)
        #expect(parts.http.requests.count == 1)
        #expect(parts.processes.invocations.isEmpty)
    }

    @Test func usageRequestIsAGETWithTheBearerTokenAccountAndStandardHeaders() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: CodexFixtures.usage)

        _ = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)

        let requests = parts.http.requests
        #expect(requests.count == 1)
        let request = try #require(requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://chatgpt.com/backend-api/wham/usage")
        #expect(request.body == nil)
        #expect(request.headers == [
            "Authorization": "Bearer FAKE-CODEX-ACCESS-TOKEN",
            "chatgpt-account-id": "00000000-1111-2222-3333-444444444444",
            "Accept": "application/json",
            "User-Agent": ProviderEnvironment.defaultUserAgent,
        ])
    }

    @Test func accountHeaderIsOmittedWhenTheFileHasNoAccountID() async throws {
        let parts = TestEnvironment.make()
        let text = #"{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{"access_token":"FAKE-CODEX-ACCESS-TOKEN","account_id":""}}"#
        CodexTestSupport.writeAuth(parts.files, text)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: CodexFixtures.usage)

        _ = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)

        let request = try #require(parts.http.requests.first)
        #expect(request.headers["chatgpt-account-id"] == nil)
        #expect(request.headers["Authorization"] == "Bearer FAKE-CODEX-ACCESS-TOKEN")
    }

    @Test func apiKeySignInIsUnavailableAndSendsNothing() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authAPIKey)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: CodexFixtures.usage)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .unavailable("Codex is signed in with an API key. Usage windows exist only for ChatGPT plans."))
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
    }

    @Test func signedOutFileNeedsLogin() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, #"{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":null,"last_refresh":null}"#)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .needsAuthentication("Codex is signed out. Run `codex login`."))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func emptyTokensCountAsNoSignIn() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, #"{"OPENAI_API_KEY":"","tokens":{"access_token":"   ","refresh_token":"FAKE-CODEX-REFRESH-TOKEN"}}"#)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .needsAuthentication("Codex is signed out. Run `codex login`."))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func missingAuthFileIsNotInstalled() async {
        let parts = TestEnvironment.make()

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .notInstalled("Codex is not signed in on this Mac."))
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
    }

    @Test func authFileThatIsNotJSONIsUnreadable() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, "not json at all")

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex sent a response Cupo could not read."))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func authFileThatIsNotAnObjectIsUnreadable() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, #"["FAKE-CODEX-ACCESS-TOKEN"]"#)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex sent a response Cupo could not read."))
    }

    @Test func authFileThatCannotBeReadIsUnreadable() async {
        let parts = TestEnvironment.make()
        // A directory where the file should be: it exists, but its contents cannot be read.
        parts.files.setFile(URL(fileURLWithPath: "/Users/tester/.codex/auth.json/inside"), "x")

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex sent a response Cupo could not read."))
        #expect(parts.http.requests.isEmpty)
    }

    @Test func successfulStatusWithANonJSONBodyIsUnreadable() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: "<html>maintenance</html>")

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex sent a response Cupo could not read."))
    }

    @Test func rateLimitCarriesTheRetryAfterSeconds() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 429, json: "{}", headers: ["Retry-After": "120"])

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .rateLimited(retryAfter: 120))
        #expect(parts.processes.invocations.isEmpty)
    }

    @Test func rateLimitWithoutRetryAfterHasNoDelay() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 429, json: "{}")

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .rateLimited(retryAfter: nil))
        #expect(parts.processes.invocations.isEmpty)
    }

    @Test(arguments: [500, 502, 503, 599])
    func serverErrorsAreTemporarilyUnavailableAndNeverStartTheCLI(status: Int) async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: status, json: "{}")
        parts.processes.setTool("codex", at: URL(fileURLWithPath: "/usr/local/bin/codex"))
        parts.processes.onConverse(tool: "codex") { _, _ in CodexFixtures.appServerLines }

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .network("Codex is temporarily unavailable."))
        #expect(parts.processes.invocations.isEmpty)
    }

    @Test func notFoundIsAnUnexpectedStatus() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 404, json: "{}")

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex answered with an unexpected status (HTTP 404)."))
        #expect(parts.processes.invocations.isEmpty)
    }

    @Test func redirectIsNotFollowedAndIsAnUnexpectedStatus() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 302, json: "{}", headers: ["Location": "https://example.com/elsewhere"])

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex answered with an unexpected status (HTTP 302)."))
        #expect(parts.http.requests.count == 1)
    }

    @Test func otherSuccessStatusesAreNotTheBody() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 204, json: "")

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex answered with an unexpected status (HTTP 204)."))
    }

    @Test func emptyBodyWithStatus200IsUnreadable() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: "")

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex sent a response Cupo could not read."))
    }

    @Test func usageBodyWithoutLimitsIsUnavailable() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: #"{"plan_type":"free"}"#)

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .unavailable("This ChatGPT plan reports no Codex limits."))
    }

    @Test func transportErrorThatIsNotAProviderErrorBecomesUnreadable() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        parts.http.on("GET", urlContaining: "wham/usage") { _ in
            throw CocoaError(.fileReadUnknown)
        }

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex sent a response Cupo could not read."))
    }

    @Test func providerErrorFromTheTransportIsPassedThrough() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        parts.http.on("GET", urlContaining: "wham/usage") { _ in
            throw ProviderError.network("The request timed out.")
        }

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .network("The request timed out."))
    }

    @Test func cancellationIsPassedThroughUnchanged() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        parts.http.on("GET", urlContaining: "wham/usage") { _ in
            throw CancellationError()
        }

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error is CancellationError)
    }
}
