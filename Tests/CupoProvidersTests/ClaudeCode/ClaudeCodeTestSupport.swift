import Foundation
import CupoCore
import CupoProviders
import CupoTestSupport

/// Shared setup for the Claude Code tests: the account, sign-in variants derived from the fixture, and the usage route.
enum ClaudeCodeTestSupport {
    static let usageEndpointFragment = "api.anthropic.com/api/oauth/usage"
    static let keychainService = "Claude Code-credentials"
    static let claudeExecutable = URL(fileURLWithPath: "/usr/local/bin/claude")

    /// Fake tokens. They appear in the fixtures, so tests can scan error messages for them.
    static let fixtureAccessToken = "FAKE-CLAUDE-ACCESS-TOKEN"
    static let renewedAccessToken = "FAKE-CLAUDE-RENEWED-ACCESS-TOKEN"

    /// `expiresAt` of the fixture sign-in, in Unix milliseconds: about seven hours after the reference time.
    static let fixtureExpiry = 1_791_762_238_157
    /// An expiry 1 000 seconds before `TestEnvironment.referenceNow`.
    static let pastExpiry = 1_791_733_000_000

    static func account(settings: [String: String] = [:]) -> AgentAccount {
        AgentAccount(name: "Claude Code", provider: .claudeCode, settings: settings)
    }

    /// The fixture sign-in with the given expiry, plan and token. Every other byte is the fixture’s own text.
    static func secret(
        expiresAt milliseconds: Int = ClaudeCodeTestSupport.fixtureExpiry,
        subscriptionType: String = "pro",
        rateLimitTier: String = "default_claude_ai",
        accessToken: String = ClaudeCodeTestSupport.fixtureAccessToken
    ) -> String {
        ClaudeCodeFixtures.keychainSecret
            .replacingOccurrences(of: "\"expiresAt\":1791762238157", with: "\"expiresAt\":\(milliseconds)")
            .replacingOccurrences(of: "\"subscriptionType\":\"pro\"", with: "\"subscriptionType\":\"\(subscriptionType)\"")
            .replacingOccurrences(of: "\"rateLimitTier\":\"default_claude_ai\"", with: "\"rateLimitTier\":\"\(rateLimitTier)\"")
            .replacingOccurrences(of: "\"accessToken\":\"\(fixtureAccessToken)\"", with: "\"accessToken\":\"\(accessToken)\"")
    }

    /// A response with the given status, body and headers. Header names are lower-cased, as `HTTPResponse` requires.
    static func response(_ status: Int, body: String = "", headers: [String: String] = [:]) -> HTTPResponse {
        let lowercased = headers.reduce(into: [String: String]()) { $0[$1.key.lowercased()] = $1.value }
        return HTTPResponse(status: status, headers: lowercased, body: Data(body.utf8))
    }

    /// The bearer token a request carries, or an empty string when it carries none.
    static func bearerToken(_ request: HTTPRequest) -> String {
        let header = request.headers["Authorization"] ?? ""
        let prefix = "Bearer "
        return header.hasPrefix(prefix) ? String(header.dropFirst(prefix.count)) : ""
    }

    /// Answers every request to the usage endpoint with `respond`, given the bearer token that request carried.
    static func routeUsage(_ http: FakeHTTPClient, respond: @escaping @Sendable (String) -> HTTPResponse) {
        http.on("GET", urlContaining: usageEndpointFragment) { request in
            respond(bearerToken(request))
        }
    }

    /// The error `operation` throws, or `nil` when it returns normally.
    static func thrownError<T>(_ operation: () async throws -> T) async -> (any Error)? {
        do {
            _ = try await operation()
            return nil
        } catch {
            return error
        }
    }

    /// Runs the provider’s fetch against the fakes in `parts`.
    static func fetch(_ parts: TestParts, settings: [String: String] = [:]) async throws -> ProviderReading {
        try await ClaudeCodeProvider().fetchUsage(for: account(settings: settings), in: parts.environment)
    }

    /// Registers the `claude` CLI. Each run writes `renewedSecret` to the keychain when one is given, as the real CLI
    /// does when it renews the session, and then exits with `exitCode`.
    static func installCLI(_ parts: TestParts, writing renewedSecret: String? = nil, exitCode: Int32 = 0) {
        parts.processes.setTool("claude", at: claudeExecutable)
        let keychain = parts.keychain
        let service = keychainService
        parts.processes.onRun(tool: "claude") { _, _ in
            if let renewedSecret {
                keychain.setItem(service: service, secret: renewedSecret)
            }
            return ProcessOutput(exitCode: exitCode)
        }
    }

    /// The argument lists of every run of the `claude` CLI, in order.
    static func claudeRuns(_ parts: TestParts) -> [[String]] {
        parts.processes.invocations
            .filter { $0.executable.lastPathComponent == "claude" }
            .map(\.arguments)
    }
}

/// Forwards every call to a fake runner and keeps the timeout each `run` was given, which the fake itself ignores.
final class ClaudeCodeRecordingRunner: ProcessRunner, @unchecked Sendable {
    private let base: FakeProcessRunner
    private let lock = NSLock()
    private var recordedTimeouts: [TimeInterval] = []

    init(base: FakeProcessRunner) {
        self.base = base
    }

    /// The timeouts of every `run` call, in order.
    var timeouts: [TimeInterval] {
        lock.withLock { recordedTimeouts }
    }

    func locate(_ tool: String) -> URL? {
        base.locate(tool)
    }

    func run(executable: URL, arguments: [String], stdin: Data?, timeout: TimeInterval) async throws -> ProcessOutput {
        lock.withLock { recordedTimeouts.append(timeout) }
        return try await base.run(executable: executable, arguments: arguments, stdin: stdin, timeout: timeout)
    }

    func converse(
        executable: URL,
        arguments: [String],
        stdinLines: [String],
        timeout: TimeInterval,
        isComplete: @escaping @Sendable (String) -> Bool
    ) async throws -> [String] {
        try await base.converse(
            executable: executable, arguments: arguments, stdinLines: stdinLines,
            timeout: timeout, isComplete: isComplete
        )
    }
}
