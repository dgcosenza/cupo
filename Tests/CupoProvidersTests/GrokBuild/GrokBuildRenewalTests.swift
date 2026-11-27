import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The renewal procedure. A simulated CLI rewrites `auth.json` when `grok models` runs, as the real CLI does.
@Suite struct GrokBuildRenewalTests {
    private let expired = ProviderError.needsAuthentication("Grok Build’s session has expired. Run `grok` to renew it.")
    private let rejected = ProviderError.needsAuthentication("Grok Build’s session was rejected. Run `grok login`.")

    /// `auth.json` after the CLI renewed the session: a new key that expires on 2026-10-12 at 09:00Z.
    private let renewed = GrokBuildFixtures.auth(key: GrokBuildFixtures.renewedKey, expiresAt: "2026-10-12T09:00:00Z")
    /// `auth.json` with the fixture key, expired at 15:00Z on 2026-10-11, before the reference instant.
    private let stillExpired = GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:00:00Z")

    /// The default install location of the CLI, used when a test wants a located tool.
    private let installed = "/opt/homebrew/bin/grok"

    /// Simulates the `grok` executable. When it runs it writes `session` to `auth.json` (if given), then either throws
    /// `thrown`, throws cancellation (`cancelled`), or exits with `exitCode`. A `nil` `path` means the tool cannot be located.
    private func installCLI(
        _ rig: GrokBuildRig,
        path: String? = "/opt/homebrew/bin/grok",
        writes session: String? = nil,
        exitCode: Int32 = 0,
        thrown: ProviderError? = nil,
        cancelled: Bool = false
    ) {
        if let path {
            rig.parts.processes.setTool("grok", at: URL(fileURLWithPath: path))
        }
        let files = rig.parts.files
        let authFile = GrokBuildRig.home.appendingPathComponent("auth.json")
        rig.parts.processes.onRun(tool: "grok") { _, _ in
            if let session {
                files.setFile(authFile, session)
            }
            if cancelled {
                throw CancellationError()
            }
            if let thrown {
                throw thrown
            }
            return ProcessOutput(exitCode: exitCode)
        }
    }

    /// Answers billing requests with 200 when they carry `key`, and with 401 otherwise.
    private func acceptOnly(_ key: String, in rig: GrokBuildRig) {
        rig.parts.http.on("GET", urlContaining: "cli-chat-proxy.grok.com/v1/billing") { request in
            guard request.headers["Authorization"] == "Bearer \(key)" else {
                return HTTPResponse(status: 401)
            }
            return HTTPResponse(status: 200, body: Data(GrokBuildFixtures.billing.utf8))
        }
    }

    /// The bearer key that each billing request carried, in order.
    private func keys(_ rig: GrokBuildRig) -> [String?] {
        rig.parts.http.requests.map { $0.headers["Authorization"] }
    }

    // MARK: Renewal before the request

    @Test func anExpiredSessionIsRenewedBeforeTheRequestAndTheRequestCarriesTheNewKey() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", stillExpired)
        installCLI(rig, writes: renewed)
        acceptOnly(GrokBuildFixtures.renewedKey, in: rig)

        let reading = try await rig.reading(for: GrokBuildRig.account())
        #expect(reading.windows.count == 1)
        #expect(reading.accountLabel == "person@example.com")

        let runs = rig.runs.runs
        #expect(runs.count == 1)
        let run = try #require(runs.first)
        #expect(run.executable == URL(fileURLWithPath: installed))
        #expect(run.arguments == ["models"])
        #expect(run.stdin == nil)
        #expect(run.timeout == 30)

        #expect(keys(rig) == ["Bearer \(GrokBuildFixtures.renewedKey)"])
    }

    @Test func aSessionThatExpiresWithinSixtySecondsIsRenewedBeforeTheRequest() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:54:20Z"))
        installCLI(rig, writes: renewed)
        acceptOnly(GrokBuildFixtures.renewedKey, in: rig)

        _ = try await rig.reading(for: GrokBuildRig.account())
        #expect(rig.runs.runs.count == 1)
        #expect(keys(rig) == ["Bearer \(GrokBuildFixtures.renewedKey)"])
    }

    @Test func aSessionOutlastingTheMarginIsUsedWithoutRenewal() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "2026-10-11T15:54:21Z"))
        installCLI(rig, writes: renewed)
        rig.serveBilling(json: GrokBuildFixtures.billing)

        _ = try await rig.reading(for: GrokBuildRig.account())
        #expect(rig.runs.runs.isEmpty)
        #expect(keys(rig) == ["Bearer \(GrokBuildFixtures.sessionKey)"])
    }

    @Test func aSessionWithoutAReadableExpiryIsNotRenewedBeforeTheRequest() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth(key: GrokBuildFixtures.sessionKey, expiresAt: "not a date"))
        installCLI(rig, writes: renewed)
        rig.serveBilling(json: GrokBuildFixtures.billing)

        _ = try await rig.reading(for: GrokBuildRig.account())
        #expect(rig.runs.runs.isEmpty)
        #expect(keys(rig) == ["Bearer \(GrokBuildFixtures.sessionKey)"])
    }

    @Test func anExpiredSessionThatTheCLIDoesNotRenewIsExpired() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", stillExpired)
        installCLI(rig)
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == expired)
        #expect(rig.runs.runs.count == 1)
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func anExpiredSessionWithNoCLIIsExpiredWithoutRunningAnything() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", stillExpired)
        installCLI(rig, path: nil)
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == expired)
        #expect(rig.runs.runs.isEmpty)
        #expect(rig.parts.http.requests.isEmpty)
    }

    // MARK: Renewal after a 401

    @Test func aRejectedSessionIsRenewedOnceAndTheRetryCarriesTheNewKey() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        installCLI(rig, writes: renewed)
        acceptOnly(GrokBuildFixtures.renewedKey, in: rig)

        let reading = try await rig.reading(for: GrokBuildRig.account())
        #expect(reading.windows.count == 1)

        let runs = rig.runs.runs
        #expect(runs.count == 1)
        let run = try #require(runs.first)
        #expect(run.arguments == ["models"])
        #expect(run.timeout == 30)

        #expect(keys(rig) == [
            "Bearer \(GrokBuildFixtures.sessionKey)",
            "Bearer \(GrokBuildFixtures.renewedKey)",
        ])
    }

    @Test func aRejectionWhoseRenewalLeavesTheSessionExpiredIsExpired() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        installCLI(rig, writes: stillExpired)
        rig.serveBilling(status: 401, json: "{}")
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == expired)
        #expect(rig.runs.runs.count == 1)
        #expect(keys(rig) == ["Bearer \(GrokBuildFixtures.sessionKey)"])
    }

    @Test func aRejectionWithNoCLIIsExpiredAndTheRequestIsNotRetried() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        installCLI(rig, path: nil)
        rig.serveBilling(status: 401, json: "{}")
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == expired)
        #expect(rig.runs.runs.isEmpty)
        #expect(keys(rig) == ["Bearer \(GrokBuildFixtures.sessionKey)"])
    }

    @Test func aSecondRejectionAfterRenewalIsRejected() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        installCLI(rig, writes: renewed)
        rig.serveBilling(status: 401, json: "{}")
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == rejected)
        #expect(rig.runs.runs.count == 1)
        #expect(keys(rig) == [
            "Bearer \(GrokBuildFixtures.sessionKey)",
            "Bearer \(GrokBuildFixtures.renewedKey)",
        ])
    }

    @Test func aRenewedSessionThatIsRejectedAgainIsRetriedOnceAndNotRenewedTwice() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", stillExpired)
        installCLI(rig, writes: renewed)
        rig.serveBilling(status: 401, json: "{}")
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == rejected)
        #expect(rig.runs.runs.count == 1)
        #expect(keys(rig) == [
            "Bearer \(GrokBuildFixtures.renewedKey)",
            "Bearer \(GrokBuildFixtures.renewedKey)",
        ])
    }

    @Test func aRejectionOfAnUnexpiredSessionIsRetriedWithTheSameKeyWhenTheCLIChangesNothing() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        installCLI(rig)
        rig.serveBilling(status: 401, json: "{}")
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == rejected)
        #expect(rig.runs.runs.count == 1)
        #expect(keys(rig) == [
            "Bearer \(GrokBuildFixtures.sessionKey)",
            "Bearer \(GrokBuildFixtures.sessionKey)",
        ])
    }

    // MARK: The CLI run

    @Test func theCLIExitCodeDoesNotDecideTheRenewal() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", stillExpired)
        installCLI(rig, writes: renewed, exitCode: 2)
        acceptOnly(GrokBuildFixtures.renewedKey, in: rig)
        let reading = try await rig.reading(for: GrokBuildRig.account())
        #expect(reading.windows.count == 1)
    }

    @Test func aCLIRunThatFailsAfterRenewingIsStillRenewed() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", stillExpired)
        installCLI(rig, writes: renewed, thrown: .network("The request timed out."))
        acceptOnly(GrokBuildFixtures.renewedKey, in: rig)
        let reading = try await rig.reading(for: GrokBuildRig.account())
        #expect(reading.windows.count == 1)
    }

    @Test func aCLIRunThatFailsWithoutRenewingLeavesTheSessionExpired() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", stillExpired)
        installCLI(rig, thrown: .notInstalled("grok could not be started."))
        let error = await rig.providerError(for: GrokBuildRig.account())
        #expect(error == expired)
    }

    @Test func aCancelledCLIRunEndsWithCancellationAndNoRequest() async {
        let rig = GrokBuildRig()
        rig.write("auth.json", stillExpired)
        installCLI(rig, cancelled: true)
        var thrown: (any Error)?
        do {
            _ = try await GrokBuildProvider().fetchUsage(for: GrokBuildRig.account(), in: rig.environment)
        } catch {
            thrown = error
        }
        #expect(thrown is CancellationError)
        #expect(rig.parts.http.requests.isEmpty)
    }

    @Test func theRenewalRunsOnlyTheModelsCommandOfTheLocatedTool() async throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", stillExpired)
        installCLI(rig, writes: renewed)
        acceptOnly(GrokBuildFixtures.renewedKey, in: rig)
        _ = try await rig.reading(for: GrokBuildRig.account())
        #expect(rig.runs.runs.map(\.arguments) == [["models"]])
        #expect(rig.runs.runs.map(\.executable) == [URL(fileURLWithPath: installed)])
    }
}
