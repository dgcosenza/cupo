import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The two overrides Grok Build honours: `homePath` for the Grok home and `cliPath` for the executable of the renewal.
@Suite struct GrokBuildSettingsTests {
    private let override = URL(fileURLWithPath: "/Volumes/Backup/grok")

    // MARK: homePath

    @Test func aHomePathOverrideIsReadInsteadOfTheDefaultHome() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth, in: override)
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let account = GrokBuildRig.account(settings: [ProviderSettingKey.homePath: "/Volumes/Backup/grok"])

        let reading = try await rig.reading(for: account)
        #expect(reading.windows.count == 1)
        #expect(reading.accountLabel == "person@example.com")
        #expect(!rig.reads.calls.isEmpty)
        #expect(rig.reads.calls.allSatisfy { $0.contains("/Volumes/Backup/grok/") })
    }

    @Test func aTildeHomePathIsExpandedAgainstTheHomeDirectory() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth, in: TestEnvironment.home.appendingPathComponent("alt-grok"))
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let account = GrokBuildRig.account(settings: [ProviderSettingKey.homePath: "~/alt-grok"])

        _ = try await rig.reading(for: account)
        #expect(rig.reads.calls.contains("contents /Users/tester/alt-grok/auth.json"))
    }

    @Test func thePlanCacheIsReadFromTheOverriddenHome() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth, in: override)
        rig.write("settings_cache.json", GrokBuildFixtures.settingsCache, in: override)
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let account = GrokBuildRig.account(settings: [ProviderSettingKey.homePath: "/Volumes/Backup/grok"])

        let reading = try await rig.reading(for: account)
        #expect(reading.planName == "SuperGrok")
    }

    @Test func theOverrideReplacesTheDefaultHomeCompletely() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let account = GrokBuildRig.account(settings: [ProviderSettingKey.homePath: "/Volumes/Empty/grok"])

        let error = await rig.providerError(for: account)
        #expect(error == .notInstalled("Grok Build is not signed in on this Mac."))
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func aBlankHomePathIsTheDefaultHome() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let account = GrokBuildRig.account(settings: [ProviderSettingKey.homePath: "   "])

        let reading = try await rig.reading(for: account)
        #expect(reading.windows.count == 1)
        #expect(rig.reads.calls.contains("contents /Users/tester/.grok/auth.json"))
    }

    // MARK: cliPath

    @Test func aCLIPathOverrideIsTheExecutableOfTheRenewal() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:00:00Z"))
        let files = rig.parts.files
        let authFile = GrokBuildRig.home.appendingPathComponent("auth.json")
        rig.parts.processes.onRun(tool: "grok") { _, _ in
            files.setFile(authFile, GrokBuildFixtures.auth(key: GrokBuildFixtures.renewedKey, expiresAt: "2026-10-12T09:00:00Z"))
            return ProcessOutput(exitCode: 0)
        }
        rig.serveBilling(json: GrokBuildFixtures.billing)
        let account = GrokBuildRig.account(settings: [ProviderSettingKey.cliPath: "/opt/custom/bin/grok"])

        _ = try await rig.reading(for: account)
        let run = try #require(rig.runs.runs.first)
        #expect(run.executable == URL(fileURLWithPath: "/opt/custom/bin/grok"))
        #expect(run.arguments == ["models"])
    }

    @Test func aTildeCLIPathIsExpandedAgainstTheHomeDirectory() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:00:00Z"))
        rig.parts.processes.onRun(tool: "grok") { _, _ in ProcessOutput(exitCode: 0) }
        let account = GrokBuildRig.account(settings: [ProviderSettingKey.cliPath: "~/bin/grok"])

        let error = await rig.providerError(for: account)
        #expect(error == .needsAuthentication("Grok Build’s session has expired. Run `grok` to renew it."))
        let run = try #require(rig.runs.runs.first)
        #expect(run.executable == URL(fileURLWithPath: "/Users/tester/bin/grok"))
    }

    @Test func aCLIPathOverrideWinsOverTheLocatedTool() async throws {
        let rig = GrokBuildRig()
        rig.parts.processes.setTool("grok", at: URL(fileURLWithPath: "/opt/homebrew/bin/grok"))
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:00:00Z"))
        rig.parts.processes.onRun(tool: "grok") { _, _ in ProcessOutput(exitCode: 0) }
        let account = GrokBuildRig.account(settings: [ProviderSettingKey.cliPath: "/opt/custom/bin/grok"])

        _ = await rig.providerError(for: account)
        let run = try #require(rig.runs.runs.first)
        #expect(run.executable == URL(fileURLWithPath: "/opt/custom/bin/grok"))
    }

    @Test func aBlankCLIPathFallsBackToTheLocatedTool() async throws {
        let rig = GrokBuildRig()
        rig.parts.processes.setTool("grok", at: URL(fileURLWithPath: "/opt/homebrew/bin/grok"))
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:00:00Z"))
        rig.parts.processes.onRun(tool: "grok") { _, _ in ProcessOutput(exitCode: 0) }
        let account = GrokBuildRig.account(settings: [ProviderSettingKey.cliPath: "  "])

        _ = await rig.providerError(for: account)
        let run = try #require(rig.runs.runs.first)
        #expect(run.executable == URL(fileURLWithPath: "/opt/homebrew/bin/grok"))
    }
}
