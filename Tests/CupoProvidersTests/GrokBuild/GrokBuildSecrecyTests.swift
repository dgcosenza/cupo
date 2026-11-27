import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The secret rules: no token reaches an error, a request outside the billing call, or a reading, and the refresh token is never used.
@Suite struct GrokBuildSecrecyTests {
    /// Every token of the fixtures, including the one the CLI writes when it renews.
    private let secrets = [GrokBuildFixtures.sessionKey, GrokBuildFixtures.refreshToken, GrokBuildFixtures.renewedKey]

    private func mentionsNoSecret(_ text: String) -> Bool {
        !secrets.contains { text.contains($0) }
    }

    /// One error per failure route the provider has, each from a fresh set of fakes. A route that returns a reading gives no entry.
    private func failures() async -> [ProviderError] {
        var collected: [ProviderError?] = []

        let noSignIn = GrokBuildRig()
        collected.append(await noSignIn.providerError(for: GrokBuildRig.account()))

        let expiredNoCLI = GrokBuildRig()
        expiredNoCLI.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:00:00Z"))
        collected.append(await expiredNoCLI.providerError(for: GrokBuildRig.account()))

        let rejectedTwice = GrokBuildRig()
        rejectedTwice.write("auth.json", GrokBuildFixtures.auth)
        rejectedTwice.parts.processes.setTool("grok", at: URL(fileURLWithPath: "/opt/homebrew/bin/grok"))
        let files = rejectedTwice.parts.files
        let authFile = GrokBuildRig.home.appendingPathComponent("auth.json")
        rejectedTwice.parts.processes.onRun(tool: "grok") { _, _ in
            files.setFile(authFile, GrokBuildFixtures.auth(key: GrokBuildFixtures.renewedKey, expiresAt: "2026-10-12T09:00:00Z"))
            return ProcessOutput(exitCode: 0)
        }
        rejectedTwice.serveBilling(status: 401, json: #"{"error":"FAKE-GROK-SESSION-KEY was rejected"}"#)
        collected.append(await rejectedTwice.providerError(for: GrokBuildRig.account()))

        for status in [403, 429, 500, 418] {
            let rig = GrokBuildRig()
            rig.write("auth.json", GrokBuildFixtures.auth)
            // The body echoes the token, which must never reach the message.
            rig.serveBilling(status: status, json: #"{"echo":"FAKE-GROK-SESSION-KEY","refresh":"FAKE-GROK-REFRESH-TOKEN"}"#)
            collected.append(await rig.providerError(for: GrokBuildRig.account()))
        }

        let unreadable = GrokBuildRig()
        unreadable.write("auth.json", GrokBuildFixtures.auth)
        unreadable.serveBilling(json: #"{"echo":"FAKE-GROK-SESSION-KEY""#)
        collected.append(await unreadable.providerError(for: GrokBuildRig.account()))

        let transport = GrokBuildRig()
        transport.write("auth.json", GrokBuildFixtures.auth)
        transport.parts.http.on("GET", urlContaining: "cli-chat-proxy.grok.com/v1/billing") { _ in
            throw ProviderError.network("The request timed out.")
        }
        collected.append(await transport.providerError(for: GrokBuildRig.account()))

        return collected.compactMap { $0 }
    }

    @Test func noErrorMessageContainsAToken() async {
        let errors = await failures()
        #expect(errors.count == 9)
        for error in errors {
            #expect(mentionsNoSecret(error.message), "The message of \(error) names a token.")
            #expect(mentionsNoSecret(String(describing: error)), "The description of \(error) names a token.")
        }
    }

    @Test func aReadingHoldsNoToken() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.write("settings_cache.json", GrokBuildFixtures.settingsCache)
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let reading = try await rig.reading(for: GrokBuildRig.account())
        #expect(mentionsNoSecret(String(describing: reading)))
    }

    @Test func theRefreshTokenIsNeverSentNorRun() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.serveBilling(json: GrokBuildFixtures.billing)
        _ = try await rig.reading(for: GrokBuildRig.account())

        for request in rig.parts.http.requests {
            #expect(!request.url.absoluteString.contains(GrokBuildFixtures.refreshToken))
            #expect(!(request.headers.values.contains { $0.contains(GrokBuildFixtures.refreshToken) }))
            #expect(request.body == nil)
        }
        for run in rig.runs.runs {
            #expect(!run.arguments.contains { $0.contains(GrokBuildFixtures.refreshToken) })
        }
    }

    @Test func onlyTheBillingEndpointIsEverContacted() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:00:00Z"))
        let files = rig.parts.files
        let authFile = GrokBuildRig.home.appendingPathComponent("auth.json")
        rig.parts.processes.onRun(tool: "grok") { _, _ in
            files.setFile(authFile, GrokBuildFixtures.auth(key: GrokBuildFixtures.renewedKey, expiresAt: "2026-10-12T09:00:00Z"))
            return ProcessOutput(exitCode: 0)
        }
        rig.parts.processes.setTool("grok", at: URL(fileURLWithPath: "/opt/homebrew/bin/grok"))
        rig.serveBilling(status: 401, json: "{}")
        _ = await rig.providerError(for: GrokBuildRig.account())

        let requests = rig.parts.http.requests
        #expect(requests.count == 2)
        for request in requests {
            #expect(request.url.host == "cli-chat-proxy.grok.com")
            #expect(request.url.path == "/v1/billing")
        }
    }

    @Test func theCLIIsOnlyAskedForItsModelsListAndNothingElse() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:00:00Z"))
        let files = rig.parts.files
        let authFile = GrokBuildRig.home.appendingPathComponent("auth.json")
        rig.parts.processes.onRun(tool: "grok") { _, _ in
            files.setFile(authFile, GrokBuildFixtures.auth(key: GrokBuildFixtures.renewedKey, expiresAt: "2026-10-12T09:00:00Z"))
            return ProcessOutput(exitCode: 0)
        }
        rig.parts.processes.setTool("grok", at: URL(fileURLWithPath: "/opt/homebrew/bin/grok"))
        rig.serveBilling(json: GrokBuildFixtures.billing)
        _ = try await rig.reading(for: GrokBuildRig.account())

        #expect(rig.runs.runs.map(\.arguments) == [["models"]])
        // The renewed key is the only key that reaches the wire after renewal, and the old key is never sent again.
        let keys = rig.parts.http.requests.compactMap { $0.headers["Authorization"] }
        #expect(keys == ["Bearer \(GrokBuildFixtures.renewedKey)"])
    }
}
